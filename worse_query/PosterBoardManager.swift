import Foundation
import Combine
import AirliftFFI

// MARK: - PosterBoard (wallpaper data store)
//
// PosterBoard (com.apple.PosterBoard) is the system app that
// manages wallpapers and the Lock Screen. Its data lives in a
// NORMAL Application data container, so everything here is
// built on the app's proven App Data machinery — the shared
// container scan (AppDataManager.shared), the fork's
// pathleak / xattr primitives (ContainerSupport.swift), and
// one sandbox extension on the container per operation (the
// fork's consumeExtension pattern, exactly like App Data
// browsing). The container root is never granted for
// enumeration; it is found in the scan results.
//
// Inside the container the layout is:
//   Library/Application Support/PRBPosterExtensionDataStore/
//     <version>/                        (e.g. 61 — the EXISTING
//                                        highest-numbered one)
//       Extensions/
//         com.apple.WallpaperKit.CollectionsPoster/descriptors/
//           <UUID>/versions/1/contents/… (one folder per
//                                        wallpaper)
//
// The apply flow follows mond's PosterBoard implementation
// (helpers/posterboard/poster.swift):
//   - the container identifier is com.apple.PosterBoard;
//     mond searches the Application root first, then
//     Data/InternalDaemon and Data/PluginKitPlugin, reading
//     the container metadata plist when the xattr is absent —
//     the same order is used here;
//   - a .tendies package is a ZIP; descriptors inside it are
//     found by the same layout rules mond uses (a "container"
//     mirror layout, loose descriptor(s) folders, or a deep
//     search for folders holding a descriptor identifier
//     file);
//   - each descriptor's internal identifier is randomized
//     (the identifier file, the userInfo plist, Wallpaper.plist)
//     exactly like mond's randomize_id;
//   - the descriptor folder itself is copied into the
//     descriptors folder under a FRESH UUID, so it can never
//     clash with an existing wallpaper;
//   - the SQLite store (PBFPosterExtensionDataStoreSQLite
//     Database.sqlite3) is deliberately NOT touched — mond
//     doesn't touch it either; SpringBoard rebuilds its view
//     of the store on respring, which is why importing or
//     deleting always ends with the respring prompt.
// Deviations from mond, by design: mond identifies containers
// only via the metadata plist (we lead with the App Data
// scan's xattr identifier, the metadata plist is the
// fallback); mond's reset deletes EVERY descriptor (we only
// ever delete descriptors this app imported, tracked by
// receipts in our App Group container); mond grants with
// create:true helpers (we hold ONE grant on the container,
// the App Data pattern); found descriptor folders are
// de-duplicated before copying (mond's deep search can meet
// the same folder twice — once through its container folder,
// once directly).
//
// Fail-safe throughout: a refused grant, an unreadable
// package, or a failed copy produces an honest state with
// the real code/message, a partially copied descriptor is
// removed again, and nothing claims success that did not
// verify. Every step logs with a [PosterBoard] prefix.
//
// Flake (v8.0, Squair — squairdev/Flake, GPL-3.0) adds
// MercuryPoster support: its mercuryhelper finds a
// descriptors folder under a com.apple.MercuryPoster
// container dir and copies each descriptor into the
// MercuryPoster descriptors store under a fresh UUID,
// WITHOUT randomizing identifiers (only its
// descriptorhelper randomizes). That discovery is ported
// here as the Flake method; Flake's hardcoded store "61"
// is NOT copied — the highest version folder is still read
// dynamically. Via Airlift writes the same descriptors
// through al_exploit_write_dir (Deploy's pattern).

struct PosterBoardReceipt: Codable, Identifiable {
    /// The fresh-UUID folder name created for this descriptor.
    let descriptorUUID: String
    /// The poster extension the descriptor belongs to.
    let ext: String
    /// The descriptor folder's path relative to the container
    /// root (captured at import time, store version included).
    let storeRelativePath: String
    /// The .tendies file the descriptor came from.
    let sourcePackage: String
    /// ISO 8601 import timestamp.
    let importedAt: String

    var id: String { descriptorUUID }
}

/// The three PosterBoard import methods (v8.0). Normal is the
/// v7.0 method, unchanged. Flake ports Squair's Flake
/// (squairdev/Flake, GPL-3.0): MercuryPoster descriptor
/// discovery (mercuryhelper) plus no identifier randomization
/// for Mercury descriptors — Flake's mercuryhelper never
/// randomizes, only its descriptorhelper does. Via Airlift
/// writes the descriptors through the Airlift exploit instead
/// of the local sandbox-extension grant.
enum PosterBoardMethod: String, CaseIterable, Identifiable {
    case normal
    case flake
    case airlift

    var id: String { rawValue }
}

final class PosterBoardManager: ObservableObject {
    static let posterBoardBundleID = "com.apple.PosterBoard"
    static let collectionsExtension = "com.apple.WallpaperKit.CollectionsPoster"
    static let photosExtension = "com.apple.PhotosUIPrivate.PhotosPosterProvider"
    /// Flake's MercuryPoster extension — WorkTweaks had zero
    /// Mercury support before v8.0 (verified by grep: no
    /// "mercury" anywhere in the app). Ported from Squair's
    /// Flake (squairdev/Flake, GPL-3.0), mercuryhelper /
    /// mercurycopy, but with the store version read
    /// dynamically (Flake hardcodes "61" — never copied).
    static let mercuryExtension = "com.apple.MercuryPoster"
    static let dataStoreRelativePath = "Library/Application Support/PRBPosterExtensionDataStore"
    /// mond's container search order: Application first (via
    /// the App Data scan), then these two roots.
    static let fallbackRoots = [
        "/var/mobile/Containers/Data/InternalDaemon",
        "/var/mobile/Containers/Data/PluginKitPlugin",
    ]

    enum LoadState {
        case idle
        case resolving
        case ready
        case blocked(String)
    }

    @Published var state: LoadState = .idle
    @Published var resolvePhase = ""
    @Published var containerPath: String?
    @Published var storeVersion: String?
    /// True when the current container was resolved over the
    /// Airlift tunnel (fix round 8, no scan) instead of the
    /// local escape — the store version is then unknown until
    /// import time, when it is read from the package's
    /// container layout. Cleared as soon as the version is
    /// known from a local read.
    @Published var resolvedViaAirlift = false
    @Published var descriptorCount = 0
    @Published var receipts: [PosterBoardReceipt] = []
    @Published var isBusy = false
    @Published var lastResult: String?

    private var resolveInFlight = false

    // MARK: Receipts (our App Group container)

    private static func receiptsDirectory() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroupResolver.resolvedGroup) else {
            return nil
        }
        return groupURL.appendingPathComponent("PosterBoardImports", isDirectory: true)
    }

    func loadReceipts() {
        guard let dir = Self.receiptsDirectory() else {
            receipts = []
            print("[PosterBoard] import records unavailable — the App Group container could not be opened")
            return
        }
        let file = dir.appendingPathComponent("imports.json")
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode([PosterBoardReceipt].self, from: data) else {
            receipts = []
            return
        }
        receipts = decoded.sorted { $0.importedAt > $1.importedAt }
        print("[PosterBoard] loaded \(receipts.count) import record(s)")
    }

    private func saveReceipts() {
        guard let dir = Self.receiptsDirectory() else { return }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let sorted = receipts.sorted { $0.importedAt > $1.importedAt }
            let data = try JSONEncoder().encode(sorted)
            try data.write(to: dir.appendingPathComponent("imports.json"))
        } catch {
            print("[PosterBoard] saving import records failed: \(error)")
        }
    }

    // MARK: Resolution

    /// The view calls this while the shared App Data scan is
    /// still running, so the page can show scan progress.
    func noteWaitingForScan() {
        if case .ready = state { return }
        guard !resolveInFlight else { return }
        state = .resolving
        resolvePhase = "Scanning containers (pathleak)…"
    }

    /// Resolve the PosterBoard container from the shared scan
    /// (plus mond's fallback roots), then read the data-store
    /// status under one grant. A no-scan Airlift resolution
    /// (resolvedViaAirlift with no store version yet) may be
    /// re-resolved here — that is how the page learns the
    /// store version locally when the user switches back to
    /// Normal / Flake.
    func resolve() {
        guard !resolveInFlight, !isBusy else { return }
        if case .ready = state, !(resolvedViaAirlift && storeVersion == nil) { return }
        resolveInFlight = true
        state = .resolving
        resolvePhase = "Resolving the PosterBoard container…"
        print("[PosterBoard] resolving the container for \(Self.posterBoardBundleID)…")
        let scanned = AppDataManager.shared.containers
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let found = self.findContainer(in: scanned)
            DispatchQueue.main.async {
                self.resolveInFlight = false
                guard let found else {
                    print("[PosterBoard] container not found (scan held \(scanned.count) container(s))")
                    self.state = .blocked("No container with the identifier \(Self.posterBoardBundleID) was found — not in the App Data scan (\(scanned.count) container(s)), not in the daemon / plug-in container roots, and not in a direct enumeration of the Application containers root. Nothing was written.")
                    return
                }
                self.containerPath = found
                self.refreshStatus()
            }
        }
    }

    /// Resolve the PosterBoard container over the Airlift
    /// tunnel (al_find_app_container) — no container scan, no
    /// escape, no local store read (fix round 8). The store
    /// version stays unknown until import time, when it is
    /// read from the package's container layout (see
    /// performImportViaAirlift). Honest failure when the
    /// transport is not ready or the tunnel lookup finds
    /// nothing; nothing is guessed. The page stays usable
    /// afterwards either way.
    func resolveViaAirlift() {
        guard !resolveInFlight else { return }
        if case .ready = state, containerPath != nil { return }
        guard TransportGate.check().isReady else {
            lastResult = "Import via Airlift needs the pairing file and the VPN tunnel — fix the transport first, then try again."
            return
        }
        resolveInFlight = true
        state = .resolving
        resolvePhase = "Resolving the PosterBoard container via Airlift…"
        print("[PosterBoard] resolving the container via Airlift (no scan)…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let found = DeployManager.findContainerViaAirlift(bundleID: Self.posterBoardBundleID)
            DispatchQueue.main.async {
                self.resolveInFlight = false
                guard let found else {
                    self.state = .idle
                    self.lastResult = "The Airlift tunnel lookup did not find a PosterBoard container — check the pairing file and the VPN tunnel, then try again. Nothing was written."
                    print("[PosterBoard] Airlift container lookup found nothing")
                    return
                }
                self.containerPath = found
                self.resolvedViaAirlift = true
                self.storeVersion = nil
                self.state = .ready
                print("[PosterBoard] container resolved via Airlift (no scan): \(found)")
            }
        }
    }

    private func setPhase(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.resolvePhase = text
        }
    }

    /// mond's search: the Application scan first (xattr
    /// identifier, then the metadata plist for candidates
    /// whose xattr could not be read), then pathleak
    /// enumeration of the InternalDaemon and PluginKitPlugin
    /// roots with the same two identification methods, then a
    /// direct pathleak enumeration of the Application
    /// containers root itself. That last step is the iOS 27.3
    /// fallback: on 27.3 the shared scan can come back empty
    /// or stale and the PosterBoard container is not found
    /// ("Could not find container for com.apple.PosterBoard"
    /// — the same failure Pocket Poster reports there), so the
    /// page re-enumerates the Application root on its own
    /// instead of trusting the scan alone. Slow, but it only
    /// runs after every other source missed.
    private func findContainer(in scanned: [AppContainer]) -> String? {
        if let hit = scanned.first(where: { $0.bundleID == Self.posterBoardBundleID }) {
            print("[PosterBoard] container found in the App Data scan: \(hit.path)")
            return hit.path
        }
        for candidate in scanned where candidate.bundleID == candidate.directoryName {
            if Self.metadataIdentifier(atPath: candidate.path) == Self.posterBoardBundleID {
                print("[PosterBoard] container found via its metadata plist: \(candidate.path)")
                return candidate.path
            }
        }
        for root in Self.fallbackRoots {
            if let found = searchRoot(root) { return found }
        }
        if let found = searchRoot(AppDataManager.rootPath) { return found }
        return nil
    }

    /// Enumerate one container root with pathleak and identify
    /// each child by xattr, then by its metadata plist.
    /// Returns the PosterBoard container path, if found there.
    private func searchRoot(_ root: String) -> String? {
        setPhase("Searching \(root)…")
        print("[PosterBoard] searching \(root)…")
        guard let children = wtPathleakChildren(root) else { return nil }
        for child in children {
            let identifier = wtContainerIdentifier(atPath: child)
            if identifier == Self.posterBoardBundleID {
                print("[PosterBoard] container found under \(root): \(child)")
                return child
            }
            if identifier == nil,
               Self.metadataIdentifier(atPath: child) == Self.posterBoardBundleID {
                print("[PosterBoard] container found under \(root) via its metadata plist: \(child)")
                return child
            }
        }
        return nil
    }

    /// mond's identification fallback: the container's
    /// metadata plist (hidden name first, then the plain one),
    /// key MCMMetadataIdentifier, read under one grant.
    static func metadataIdentifier(atPath path: String) -> String? {
        let handle = consumeExtension(path)
        guard handle > 0 else { return nil }
        defer { releaseExtension(handle) }

        for name in [".com.apple.mobile_container_manager.metadata.plist",
                     "com.apple.mobile_container_manager.metadata.plist"] {
            let url = URL(fileURLWithPath: (path as NSString).appendingPathComponent(name))
            guard let data = try? Data(contentsOf: url),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                continue
            }
            if let identifier = plist["MCMMetadataIdentifier"] as? String {
                return identifier
            }
        }
        return nil
    }

    /// Read the data-store status (version folder + descriptor
    /// count) under one grant on the container. Also used to
    /// refresh after an import or delete.
    private func refreshStatus() {
        guard let containerPath else { return }
        let handle = consumeExtension(containerPath)
        print("[PosterBoard] grant for \(containerPath) -> \(handle)")
        guard handle > 0 else {
            state = .blocked("The sandbox extension for the PosterBoard container was refused (code \(handle)). Nothing was read or written.")
            return
        }
        defer { releaseExtension(handle) }

        let storePath = (containerPath as NSString).appendingPathComponent(Self.dataStoreRelativePath)
        guard let version = Self.highestVersionFolder(in: storePath) else {
            print("[PosterBoard] data store not found at \(storePath)")
            state = .blocked("PosterBoard's data store was not found — \(storePath) is missing or has no numbered version folder. Nothing was written.")
            return
        }
        storeVersion = version
        descriptorCount = Self.descriptorCount(container: containerPath, version: version)
        // The version is now known from a local read — a
        // no-scan Airlift resolution is over.
        resolvedViaAirlift = false
        state = .ready
        print("[PosterBoard] ready — store version \(version), \(descriptorCount) descriptor(s)")
    }

    /// After a no-scan Airlift import, try once to read the
    /// store version under a local grant (iOS 26/27) so later
    /// imports know it — but never block the page when the
    /// grant is refused (iOS 17/18): the import already
    /// succeeded and the page stays usable. Leaves the state
    /// alone, unlike refreshStatus().
    private func tryRefreshStoreVersion() {
        guard let containerPath else { return }
        let handle = consumeExtension(containerPath)
        guard handle > 0 else {
            print("[PosterBoard] no local grant after no-scan Airlift import — store version stays unknown")
            return
        }
        defer { releaseExtension(handle) }
        let storePath = (containerPath as NSString).appendingPathComponent(Self.dataStoreRelativePath)
        guard let version = Self.highestVersionFolder(in: storePath) else { return }
        storeVersion = version
        descriptorCount = Self.descriptorCount(container: containerPath, version: version)
        resolvedViaAirlift = false
        print("[PosterBoard] store version read after no-scan import: \(version)")
    }

    /// The existing highest-numbered version folder inside the
    /// data store — never an invented one.
    private static func highestVersionFolder(in storePath: String) -> String? {
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: storePath) else {
            return nil
        }
        let numeric = children.filter { !$0.isEmpty && $0.allSatisfy { $0.isNumber } }
        return numeric.max { (Int($0) ?? 0) < (Int($1) ?? 0) }
    }

    /// The data-store version carried by a .tendies package's
    /// container layout — the highest numeric folder under
    /// PRBPosterExtensionDataStore, in the package's
    /// container/ mirror or a top-level Library/ mirror.
    /// Nil for loose-descriptor packages: they carry no
    /// version, so the version must come from local
    /// resolution instead. Never invented, only read.
    private static func storeVersion(in staging: URL) -> String? {
        let fm = FileManager.default
        let roots = [
            staging.appendingPathComponent("container/Library/Application Support/PRBPosterExtensionDataStore"),
            staging.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore"),
        ]
        for root in roots {
            guard let children = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            let numeric = children.filter { !$0.isEmpty && $0.allSatisfy { $0.isNumber } }
            if let best = numeric.max(by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) {
                return best
            }
        }
        return nil
    }

    private static func descriptorsPath(container: String, version: String, ext: String) -> String {
        ((container as NSString).appendingPathComponent(dataStoreRelativePath) as NSString)
            .appendingPathComponent(version) + "/Extensions/\(ext)/descriptors"
    }

    private static func descriptorCount(container: String, version: String) -> Int {
        var total = 0
        for ext in [collectionsExtension, photosExtension, mercuryExtension] {
            let path = descriptorsPath(container: container, version: version, ext: ext)
            guard let children = try? FileManager.default.contentsOfDirectory(atPath: path) else { continue }
            for child in children {
                var isDirectory: ObjCBool = false
                let full = (path as NSString).appendingPathComponent(child)
                if FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory), isDirectory.boolValue {
                    total += 1
                }
            }
        }
        return total
    }

    // MARK: Import

    /// Import one .tendies package. The completion reports
    /// whether at least one descriptor was written and
    /// verified (the view then offers the respring prompt).
    /// Normal is the v7.0 import, unchanged; Flake adds
    /// MercuryPoster discovery and keeps Mercury identifiers.
    func importPackage(url: URL, method: PosterBoardMethod = .normal, completion: @escaping (Bool) -> Void) {
        guard let containerPath, let version = storeVersion,
              case .ready = state, !isBusy else {
            completion(false)
            return
        }
        isBusy = true
        lastResult = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let outcome = self.performImport(url: url, containerPath: containerPath, version: version, method: method)
            DispatchQueue.main.async {
                self.isBusy = false
                self.lastResult = outcome.message
                if outcome.written > 0 {
                    self.receipts.append(contentsOf: outcome.newReceipts)
                    self.saveReceipts()
                    AppDataManager.shared.invalidateScanCache()
                    self.refreshStatus()
                }
                completion(outcome.written > 0)
            }
        }
    }

    // MARK: Import via Airlift
    //
    // Same package flow as Normal (extract → find → receipt),
    // but the copy step goes through the Airlift exploit
    // instead of the local sandbox-extension grant — the
    // Deploy via Airlift treatment (fix rounds 5–7), adapted
    // to descriptors:
    //
    //   1. Descriptors always land under a FRESH UUID, so
    //      nothing already in the store is ever overwritten:
    //      there is nothing to back up and nothing to clear.
    //      The receipt (imports.json) is the record, and
    //      delete (local grant) is the removal path.
    //   2. The destination folders are created locally under
    //      the held grant first (the Normal import does
    //      exactly this) — write_dir moves files into a
    //      folder, it never creates one, and the FFI has no
    //      mkdir primitive. On iOS 17/18 the grant is
    //      refused, so the import fails honestly here instead
    //      of attempting a write that cannot land.
    //   3. Each target folder is canary-gated
    //      (al_exploit_run, Deploy's shared helper) BEFORE
    //      any write; a folder the canary does not confirm
    //      is never written.
    //   4. Descriptor files are grouped by parent
    //      directory, each group staged FLAT (leaf names
    //      only) and written with one al_exploit_write_dir
    //      call whose target is that group's parent dir
    //      (FFI target normalized /private/var/ → /var/,
    //      Deploy's shared helper). Hidden files (leaf
    //      starts with '.') are set aside and reported —
    //      neither FFI path can carry them.
    //   5. Every written file is size-checked against its
    //      expected size; a descriptor with any failed file
    //      is removed whole, so a partial wallpaper never
    //      stays in the store.
    //
    // NO SCAN (fix round 8): the container comes from
    // resolveViaAirlift (al_find_app_container over the
    // tunnel), never from the App Data scan — so resolution
    // no longer needs the escape, which cannot resolve the
    // container on iOS 17/18 at all. The store version is
    // then unknown until import time, when it is read from
    // the package's container layout (storeVersion(in:)); a
    // loose-descriptor package carries no version, so that
    // import fails honestly and tells the user to use a
    // container-layout package or let the page resolve from
    // the scan first. (On iOS 17/18 the write itself still
    // cannot run — see limit 1 below — but the page reaches
    // the honest failure instead of being blocked at the
    // scan.)
    //
    // HONEST LIMITS:
    //   1. On iOS 17/18 the import cannot land: the
    //      fresh-UUID folders cannot be created without a
    //      local grant, and the FFI has no mkdir primitive.
    //      (Deploy's files land there only because their
    //      parent folders already exist in the target app.)
    //      The one FFI primitive that could create a fresh
    //      folder is al_exploit_inject_folder (a directory-
    //      asset move onto a non-existent destination) —
    //      Deploy removed it in round 5 because its rc=0
    //      proves nothing and it silently fails on existing
    //      folders; it was never proven for fresh folders,
    //      so it is NOT used here.
    //   2. The exact atc-side refusal reason is not
    //      observable from the app — the FFI never reads
    //      atc's post-FileComplete responses.
    //   3. Discovery is Normal's, not Flake's: MercuryPoster
    //      descriptors are only found inside a container
    //      layout, as before — Flake's Mercury discovery is
    //      not combined with this write path.

    func importViaAirlift(url: URL, completion: @escaping (Bool) -> Void) {
        guard let containerPath,
              case .ready = state, !isBusy else {
            completion(false)
            return
        }
        guard TransportGate.check().isReady else {
            lastResult = "Import via Airlift needs the pairing file and the VPN tunnel — fix the transport first, then try again."
            completion(false)
            return
        }
        isBusy = true
        lastResult = nil
        // The store version may be nil here (no-scan
        // resolution) — it is derived from the package at
        // import time, never guessed.
        let version = storeVersion
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let outcome = self.performImportViaAirlift(url: url, containerPath: containerPath, version: version)
            DispatchQueue.main.async {
                self.isBusy = false
                self.lastResult = outcome.message
                if outcome.written > 0 {
                    self.receipts.append(contentsOf: outcome.newReceipts)
                    self.saveReceipts()
                    AppDataManager.shared.invalidateScanCache()
                    if self.resolvedViaAirlift {
                        self.tryRefreshStoreVersion()
                    } else {
                        self.refreshStatus()
                    }
                }
                completion(outcome.written > 0)
            }
        }
    }

    // MARK: Install a wallpaper built here

    /// Installs a descriptor folder built by PosterBoardMaker:
    /// same grant / copy / verify / receipt path as a .tendies
    /// import, so a made wallpaper is listed and deletable
    /// exactly like an imported one. The builder already gave
    /// the descriptor a fresh random ID, so — unlike imports —
    /// the ID is NOT re-randomized here: the folder and file
    /// names match the IDs inside the plists.
    func installBuiltDescriptor(folder: URL, name: String, completion: @escaping (Bool) -> Void) {
        guard let containerPath, let version = storeVersion,
              case .ready = state, !isBusy else {
            completion(false)
            return
        }
        isBusy = true
        lastResult = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var message = ""
            var written = false
            var newReceipt: PosterBoardReceipt?
            let handle = consumeExtension(containerPath)
            print("[PosterBoard] grant for maker install -> \(handle)")
            if handle > 0 {
                defer { releaseExtension(handle) }
                let destDir = Self.descriptorsPath(container: containerPath, version: version, ext: Self.collectionsExtension)
                do {
                    try FileManager.default.createDirectory(atPath: destDir, withIntermediateDirectories: true)
                    let destName = UUID().uuidString
                    let dest = (destDir as NSString).appendingPathComponent(destName)
                    try FileManager.default.copyItem(atPath: folder.path, toPath: dest)
                    let sourceCount = Self.recursiveFileCount(folder)
                    let destCount = Self.recursiveFileCount(URL(fileURLWithPath: dest))
                    if destCount == sourceCount {
                        written = true
                        newReceipt = PosterBoardReceipt(
                            descriptorUUID: destName,
                            ext: Self.collectionsExtension,
                            storeRelativePath: "\(Self.dataStoreRelativePath)/\(version)/Extensions/\(Self.collectionsExtension)/descriptors/\(destName)",
                            sourcePackage: "Wallpaper Maker — \(name)",
                            importedAt: ISO8601DateFormatter().string(from: Date())
                        )
                        message = "Created “\(name)” (\(destCount) file(s)). Respring to see it in the wallpaper gallery."
                        print("[PosterBoard] installed maker wallpaper \(destName) (\(destCount) file(s))")
                    } else {
                        try? FileManager.default.removeItem(atPath: dest)
                        message = "Verification failed for “\(name)” (\(destCount) of \(sourceCount) files) — partial copy removed, nothing was installed."
                        print("[PosterBoard] maker verify failed for \(destName) — partial copy removed")
                    }
                } catch {
                    message = "Installing “\(name)” failed: \(error.localizedDescription)"
                    print("[PosterBoard] maker install failed: \(error)")
                }
            } else {
                message = "The sandbox extension for the PosterBoard container was refused (code \(handle)). Nothing was written."
            }
            DispatchQueue.main.async {
                self.isBusy = false
                self.lastResult = message
                if written, let receipt = newReceipt {
                    self.receipts.append(receipt)
                    self.saveReceipts()
                    AppDataManager.shared.invalidateScanCache()
                    self.refreshStatus()
                }
                completion(written)
            }
        }
    }

    private struct ImportOutcome {
        var written = 0
        var failed = 0
        var newReceipts: [PosterBoardReceipt] = []
        var message = ""
    }

    /// One import record for a descriptor written under a
    /// fresh UUID. The stored relative path (store version
    /// included) is what delete uses, so it works for
    /// MercuryPoster descriptors exactly like the others.
    private static func receipt(ext: String, destName: String, version: String, sourcePackage: String) -> PosterBoardReceipt {
        PosterBoardReceipt(
            descriptorUUID: destName,
            ext: ext,
            storeRelativePath: "\(dataStoreRelativePath)/\(version)/Extensions/\(ext)/descriptors/\(destName)",
            sourcePackage: sourcePackage,
            importedAt: ISO8601DateFormatter().string(from: Date())
        )
    }

    /// One file of a descriptor, planned for the Airlift
    /// write: where it comes from on disk, which folder it
    /// belongs to inside the target container, and how big
    /// it must be after the write (the size check).
    private struct PlannedFile {
        let source: URL
        let leaf: String
        /// Container-relative destination parent dir.
        let parent: String
        /// Parent dir inside the descriptor ("" at the top)
        /// — used to create the folders locally first.
        let parentWithinDescriptor: String
        /// Container-relative destination path.
        let relativePath: String
        let size: Int64
        let hidden: Bool
        let destName: String
        let ext: String
    }

    /// One descriptor, planned for the Airlift write.
    private struct PlannedDescriptor {
        let ext: String
        let destName: String
        let files: [PlannedFile]
    }

    /// Every regular file inside one descriptor folder, with
    /// its parent inside the descriptor ("" at the top), its
    /// leaf name, its size, and whether it is hidden (leaf
    /// starts with '.'). Hidden files are listed so they can
    /// be reported — neither FFI path can carry them
    /// (write_dir skips them in Rust). Sizes are read here,
    /// AFTER identifier randomization, because
    /// re-serializing a plist can change its byte count.
    private static func descriptorFiles(in folder: URL, ext: String, destName: String, version: String) -> [PlannedFile] {
        let fm = FileManager.default
        var out: [PlannedFile] = []
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: []) else {
            return out
        }
        let folderPath = folder.path
        let storeParent = "\(dataStoreRelativePath)/\(version)/Extensions/\(ext)/descriptors/\(destName)"
        for case let file as URL in enumerator {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            guard file.path.hasPrefix(folderPath + "/") else { continue }
            let rel = String(file.path.dropFirst(folderPath.count + 1))
            guard !rel.split(separator: "/").map(String.init).contains("__MACOSX") else { continue }
            let leaf = file.lastPathComponent
            let parentWithin = (rel as NSString).deletingLastPathComponent
            let parent = parentWithin.isEmpty ? storeParent : storeParent + "/\(parentWithin)"
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            out.append(PlannedFile(
                source: file,
                leaf: leaf,
                parent: parent,
                parentWithinDescriptor: parentWithin,
                relativePath: parent + "/\(leaf)",
                size: size,
                hidden: leaf.hasPrefix("."),
                destName: destName,
                ext: ext
            ))
        }
        return out
    }

    /// Stage one parent folder's files FLAT (leaf names
    /// only) into a fresh temp dir, ready for a single
    /// al_exploit_write_dir call whose target is that
    /// folder. Flat is a hard requirement: write_dir only
    /// collects files sitting directly at the top level of
    /// its source dir. The files are read from disk (unlike
    /// Deploy's in-memory payloads), so a symlink resolves
    /// to its target bytes. Nil when staging fails.
    private static func stageFlatFilesForAirlift(_ files: [PlannedFile]) -> URL? {
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("posterboard-airlift-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
            for file in files {
                let data = try Data(contentsOf: file.source)
                try data.write(to: stageDir.appendingPathComponent(file.leaf))
            }
            return stageDir
        } catch {
            print("[PosterBoard] Airlift staging failed: \(error)")
            try? FileManager.default.removeItem(at: stageDir)
            return nil
        }
    }

    /// The Airlift write, Deploy-style (fix round 9): the
    /// descriptors are grouped by parent directory, each
    /// group staged FLAT (leaf names only) and written with
    /// one al_exploit_write_dir call whose target is that
    /// group's parent dir — after the folders are created
    /// locally under the held grant and each folder is
    /// canary-gated. Every written file is size-checked
    /// afterwards; a descriptor with any failed file is
    /// removed whole. `version` may be nil (no-scan
    /// resolution) — it is then read from the package's
    /// container layout, never guessed.
    ///
    /// No backup, no clear: descriptors always land under a
    /// FRESH UUID, so nothing already in the store is ever
    /// overwritten — there is nothing to back up and nothing
    /// to clear. The receipt (imports.json) is the record,
    /// and delete (local grant) is the removal path.
    private func performImportViaAirlift(url: URL, containerPath: String, version: String?) -> ImportOutcome {
        let fm = FileManager.default
        var outcome = ImportOutcome()

        guard Self.receiptsDirectory() != nil else {
            print("[PosterBoard] Airlift import aborted — the App Group container is unavailable")
            outcome.message = "The app's group container is unavailable, so the import could not be recorded. Nothing was written."
            return outcome
        }

        var stageMessage = ""
        guard let staged = stagePackage(url: url, message: &stageMessage) else {
            outcome.message = stageMessage
            return outcome
        }
        defer { try? fm.removeItem(at: staged.staging) }

        // No-scan resolution leaves the store version unknown:
        // read it from the package's container layout. A loose
        // package carries no version — fail honestly instead
        // of writing into a guessed store folder.
        let effectiveVersion = version ?? Self.storeVersion(in: staged.staging)
        guard let effectiveVersion else {
            print("[PosterBoard] Airlift import aborted — no store version in the package and none resolved locally")
            outcome.message = "The PosterBoard data-store version could not be determined — this package has no container layout carrying it, and the container was resolved via Airlift without a scan. Use a container-layout package, or let the page resolve the container from the App Data scan first (Normal / Mercury Poster). Nothing was written."
            return outcome
        }
        let version = effectiveVersion

        // Discovery is Normal's, not Flake's (see the method
        // comment on importViaAirlift).
        let found = Self.findDescriptors(in: staged.staging, includeMercury: false)
        let total = found.values.reduce(0) { $0 + $1.count }
        guard total > 0 else {
            print("[PosterBoard] no descriptors found in \(staged.packageName)")
            outcome.message = "No descriptors found in \(staged.packageName)."
            return outcome
        }
        print("[PosterBoard] Airlift \(staged.packageName): \(total) descriptor(s) found")

        // Plan every descriptor: fresh UUID, identifiers
        // randomized like Normal (sizes are read AFTER
        // randomization — re-serializing a plist can change
        // its byte count), every regular file listed with
        // its parent inside the descriptor and its size.
        var planned: [PlannedDescriptor] = []
        var hiddenTotal = 0
        for (ext, folders) in found {
            for folder in folders {
                Self.randomizeIdentifier(in: folder)
                let destName = UUID().uuidString
                let files = Self.descriptorFiles(in: folder, ext: ext, destName: destName, version: version)
                hiddenTotal += files.filter { $0.hidden }.count
                planned.append(PlannedDescriptor(ext: ext, destName: destName, files: files))
            }
        }
        // A descriptor with no writable files (only hidden
        // ones, or an empty folder) can never land — count
        // it failed, without creating folders for it.
        let writableDescriptors = planned.filter { $0.files.contains { !$0.hidden } }

        // 1. Hold the grant across the whole import (folder
        // creation / canary / write / verification all need
        // it — Deploy's pattern). When the grant is refused
        // (iOS 17/18) the destination folders cannot be
        // created at all — write_dir moves files into a
        // folder, it never creates one, and the FFI has no
        // mkdir primitive — so the import fails honestly
        // here instead of attempting a write that cannot
        // land and reporting it "Sent".
        let handle = consumeExtension(containerPath)
        let hadGrant = handle > 0
        print("[PosterBoard] Airlift grant for \(containerPath) -> \(handle)")
        guard hadGrant else {
            print("[PosterBoard] Airlift import aborted — no local grant, the destination folders cannot be created (iOS 17/18)")
            outcome.message = "Import via Airlift cannot prepare the destination folders on this iOS version — the PosterBoard container needs a local grant to create the new wallpaper folders, and the Airlift exploit has no way to create folders. Nothing was written."
            return outcome
        }
        defer { releaseExtension(handle) }

        guard !writableDescriptors.isEmpty else {
            print("[PosterBoard] Airlift import aborted — no writable files in \(staged.packageName) (only hidden files)")
            outcome.message = "Import via Airlift failed — \(staged.packageName) holds only hidden files, which the Airlift exploit cannot carry (it skips files whose name starts with '.'). Nothing was written."
            return outcome
        }

        // 2. Create every destination parent folder locally
        // under the grant (the Normal import does exactly
        // this). Only empty folders for fresh UUIDs are
        // created; nothing already in the store is touched.
        // A descriptor whose tree cannot be created fails
        // honestly and is never written.
        var createFailed: Set<String> = []
        for desc in writableDescriptors {
            let root = Self.descriptorsPath(container: containerPath, version: version, ext: desc.ext) + "/\(desc.destName)"
            var parents = Set<String>([root])
            for file in desc.files where !file.hidden {
                if file.parentWithinDescriptor.isEmpty {
                    parents.insert(root)
                } else {
                    parents.insert((root as NSString).appendingPathComponent(file.parentWithinDescriptor))
                }
            }
            for parent in parents {
                do {
                    try fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
                } catch {
                    print("[PosterBoard] Airlift could not create \(parent): \(error) — descriptor \(desc.destName) will not be written")
                    createFailed.insert(desc.destName)
                    break
                }
            }
        }
        let creatableDescriptors = writableDescriptors.filter { !createFailed.contains($0.destName) }

        // 3. Canary-gate each target folder BEFORE any write
        // (Deploy fix 7, shared helper). write_dir's rc=0
        // proves only that FileComplete messages were sent —
        // the FFI never reads atc's post-FileComplete
        // responses — so a folder is only written after the
        // FFI's own canary (al_exploit_run) confirms a write
        // lands there. A folder the canary does not confirm
        // is never written; its descriptor fails as a whole.
        "10.7.0.1".withCString { _ = al_set_target_host($0) }
        let pairingPath = PairingController.pairingFilePath()
        var groups: [String: [PlannedFile]] = [:]
        for desc in creatableDescriptors {
            for file in desc.files where !file.hidden {
                groups[file.parent, default: []].append(file)
            }
        }
        var canaryFailedParents: Set<String> = []
        var canaryDetail: [String: String] = [:]
        for parent in groups.keys.sorted() {
            let targetDir = (containerPath as NSString).appendingPathComponent(parent)
            let ffiTargetDir = DeployManager.airliftTargetPath(targetDir)
            let canary = DeployManager.airliftCanaryConfirmed(targetDir: ffiTargetDir, pairingPath: pairingPath)
            print("[PosterBoard] Airlift canary for \(parent) -> \(ffiTargetDir): \(canary.confirmed ? "confirmed" : "NOT confirmed") (\(canary.detail))")
            if canary.confirmed { continue }
            canaryFailedParents.insert(parent)
            canaryDetail[parent] = canary.detail
        }

        // 4. Write one parent folder at a time (Deploy fix
        // 5): each group stages its files FLAT (leaf names
        // only) and goes through al_exploit_write_dir with
        // the target set to that group's parent dir (FFI
        // target normalized /private/var/ → /var/, Deploy
        // fix 7). A folder the canary did not confirm is
        // never written.
        var writeFailedParents: Set<String> = []
        var writeError: [String: String] = [:]
        for parent in groups.keys.sorted() {
            guard !canaryFailedParents.contains(parent) else { continue }
            let groupFiles = groups[parent] ?? []
            guard let flatStageDir = Self.stageFlatFilesForAirlift(groupFiles) else {
                writeFailedParents.insert(parent)
                writeError[parent] = "The files could not be staged for the Airlift write"
                print("[PosterBoard] Airlift staging failed for folder \(parent)")
                continue
            }
            defer { try? fm.removeItem(at: flatStageDir) }
            let targetDir = (containerPath as NSString).appendingPathComponent(parent)
            let ffiTargetDir = DeployManager.airliftTargetPath(targetDir)
            var callError: UnsafeMutablePointer<CChar>? = nil
            let callRc = pairingPath.withCString { pairC in
                flatStageDir.path.withCString { srcC in
                    ffiTargetDir.withCString { tgtC in
                        al_exploit_write_dir(pairC, srcC, tgtC, nil, nil, &callError)
                    }
                }
            }
            if let p = callError {
                if writeError[parent] == nil { writeError[parent] = String(validatingUTF8: p) ?? "exploit error" }
                al_string_free(p)
            }
            print("[PosterBoard] Airlift write_dir rc=\(callRc) for \(parent) (\(groupFiles.count) file(s)) -> \(ffiTargetDir)")
            if callRc != 0 {
                writeFailedParents.insert(parent)
                if writeError[parent] == nil { writeError[parent] = "exploit error (rc=\(callRc))" }
            }
        }

        // 5. Verify every written file by size (Deploy fix
        // 5): expected vs actual bytes in the Log. A
        // descriptor with ANY failed file is removed whole
        // — a partial wallpaper must never stay in the
        // store. (No auto-restore: nothing pre-existed at
        // a fresh UUID, so there is no original to restore.)
        var failedDescriptors: Set<String> = []
        for desc in creatableDescriptors {
            var ok = true
            for file in desc.files where !file.hidden {
                if canaryFailedParents.contains(file.parent) {
                    print("[PosterBoard] Airlift \(desc.destName)/\(file.leaf) not written — canary failed for \(file.parent): \(canaryDetail[file.parent] ?? "write not confirmed")")
                    ok = false
                    continue
                }
                if writeFailedParents.contains(file.parent) {
                    print("[PosterBoard] Airlift \(desc.destName)/\(file.leaf) not written — write failed for \(file.parent): \(writeError[file.parent] ?? "exploit error")")
                    ok = false
                    continue
                }
                let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
                let size = (try? fm.attributesOfItem(atPath: destPath))?[.size] as? NSNumber
                if size?.int64Value == file.size {
                    continue
                }
                let foundSize = size?.int64Value
                print("[PosterBoard] Airlift size check \(file.relativePath): expected \(file.size) bytes, found \(foundSize.map { "\($0) bytes" } ?? "no file")")
                ok = false
            }
            guard ok else {
                failedDescriptors.insert(desc.destName)
                let root = Self.descriptorsPath(container: containerPath, version: version, ext: desc.ext) + "/\(desc.destName)"
                try? fm.removeItem(atPath: root)
                print("[PosterBoard] Airlift removed partial descriptor \(desc.destName)")
                continue
            }
        }

        // Receipts only for fully verified descriptors.
        for desc in planned {
            if createFailed.contains(desc.destName) {
                outcome.failed += 1
                print("[PosterBoard] Airlift \(desc.destName) failed — destination folders could not be created")
                continue
            }
            if !desc.files.contains(where: { !$0.hidden }) {
                outcome.failed += 1
                print("[PosterBoard] Airlift \(desc.destName) failed — only hidden files, which Airlift cannot carry")
                continue
            }
            if failedDescriptors.contains(desc.destName) {
                outcome.failed += 1
                continue
            }
            outcome.written += 1
            outcome.newReceipts.append(Self.receipt(ext: desc.ext, destName: desc.destName, version: version, sourcePackage: staged.packageName))
            let writableCount = desc.files.filter { !$0.hidden }.count
            print("[PosterBoard] Airlift imported \(desc.destName) (\(desc.ext), \(writableCount) file(s))")
        }

        if outcome.written > 0, outcome.failed == 0 {
            outcome.message = hiddenTotal > 0
                ? "Imported \(outcome.written) wallpaper(s) from \(staged.packageName) via Airlift — \(hiddenTotal) hidden file(s) could not be written via Airlift (details in the Log)."
                : "Imported \(outcome.written) wallpaper(s) from \(staged.packageName) via Airlift."
        } else if outcome.written > 0 {
            outcome.message = "Imported \(outcome.written) wallpaper(s) from \(staged.packageName) via Airlift — \(outcome.failed) could not be written (details in the Log)."
        } else {
            outcome.message = "Import via Airlift failed — none of the \(total) descriptor(s) in \(staged.packageName) could be written. Nothing was imported."
        }
        return outcome
    }

    /// A package extracted into staging, ready for its
    /// descriptors to be found and written. The caller owns
    /// the staging dir and removes it.
    private struct StagedPackage {
        let staging: URL
        let packageName: String
    }

    /// Read a .tendies package (ZIP check, entry read, safe
    /// extraction into our own temp dir). Shared by the Normal
    /// / Flake import and the Airlift import, so a bad package
    /// is rejected exactly the same way by both. Returns nil
    /// with the honest message when the package cannot be used.
    private func stagePackage(url: URL, message: inout String) -> StagedPackage? {
        let fm = FileManager.default
        let packageName = url.lastPathComponent
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            print("[PosterBoard] could not read \(packageName)")
            message = "Could not read \(packageName)."
            return nil
        }
        // mond's not-a-zip check: a ZIP starts with "PK".
        guard data.count >= 4, data[0] == 0x50, data[1] == 0x4B else {
            print("[PosterBoard] \(packageName) is not a zip archive")
            message = "\(packageName) is not a valid .tendies/zip archive."
            return nil
        }
        let entries: [String: Data]
        switch DeployManager.zipEntries(from: data) {
        case .success(let dict):
            entries = dict
        case .failure(let error):
            print("[PosterBoard] zip read failed for \(packageName): \(error.message)")
            message = error.message
            return nil
        }
        // Extract to a staging folder in our own temporary
        // directory (no grant needed there).
        let staging = fm.temporaryDirectory.appendingPathComponent("posterboard-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            for (name, bytes) in entries {
                if name.hasSuffix("/") { continue }
                let components = name.split(separator: "/").map(String.init)
                if components.isEmpty || components.contains("__MACOSX") { continue }
                if components.contains("..") {
                    print("[PosterBoard] package contains an unsafe path: \(name)")
                    message = "The package contains an unsafe path (\(name)) — rejected whole, nothing was written."
                    return nil
                }
                let dest = components.reduce(staging) { $0.appendingPathComponent($1) }
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: dest)
            }
        } catch {
            print("[PosterBoard] extraction failed for \(packageName): \(error)")
            message = "Extracting \(packageName) failed: \(error.localizedDescription)"
            return nil
        }
        return StagedPackage(staging: staging, packageName: packageName)
    }

    private func performImport(url: URL, containerPath: String, version: String, method: PosterBoardMethod) -> ImportOutcome {
        let fm = FileManager.default
        var outcome = ImportOutcome()

        // Imports are recorded so they can be listed and
        // deleted again — without the records store there is
        // no import (the same stance Deploy takes).
        guard Self.receiptsDirectory() != nil else {
            print("[PosterBoard] import aborted — the App Group container is unavailable")
            outcome.message = "The app's group container is unavailable, so the import could not be recorded. Nothing was written."
            return outcome
        }

        var stageMessage = ""
        guard let staged = stagePackage(url: url, message: &stageMessage) else {
            outcome.message = stageMessage
            return outcome
        }
        defer { try? fm.removeItem(at: staged.staging) }

        // Flake is the only method that looks for MercuryPoster
        // descriptors outside a container layout — Normal is
        // the v7.0 discovery, unchanged (a container-layout
        // package can still carry a Mercury extension there,
        // exactly as before).
        let found = Self.findDescriptors(in: staged.staging, includeMercury: method == .flake)
        let total = found.values.reduce(0) { $0 + $1.count }
        guard total > 0 else {
            print("[PosterBoard] no descriptors found in \(staged.packageName)")
            outcome.message = "No descriptors found in \(staged.packageName)."
            return outcome
        }
        print("[PosterBoard] \(staged.packageName): \(total) descriptor(s) found")

        // One grant on the container for the whole import.
        let handle = consumeExtension(containerPath)
        print("[PosterBoard] grant for import -> \(handle)")
        guard handle > 0 else {
            outcome.message = "The sandbox extension for the PosterBoard container was refused (code \(handle)). Nothing was written."
            return outcome
        }
        defer { releaseExtension(handle) }

        for (ext, folders) in found {
            let destDir = Self.descriptorsPath(container: containerPath, version: version, ext: ext)
            do {
                try fm.createDirectory(atPath: destDir, withIntermediateDirectories: true)
            } catch {
                outcome.failed += folders.count
                print("[PosterBoard] could not create \(destDir): \(error)")
                continue
            }
            for folder in folders {
                // Flake's mercuryhelper never randomizes
                // Mercury descriptors — they keep their original
                // identifiers. Every other descriptor is
                // randomized exactly like mond's randomize_id.
                if !(method == .flake && ext == Self.mercuryExtension) {
                    Self.randomizeIdentifier(in: folder)
                }
                let destName = UUID().uuidString
                let dest = (destDir as NSString).appendingPathComponent(destName)
                do {
                    try fm.copyItem(atPath: folder.path, toPath: dest)
                } catch {
                    outcome.failed += 1
                    print("[PosterBoard] copying \(folder.lastPathComponent) failed: \(error)")
                    continue
                }
                let sourceCount = Self.recursiveFileCount(folder)
                let destCount = Self.recursiveFileCount(URL(fileURLWithPath: dest))
                guard destCount == sourceCount else {
                    try? fm.removeItem(atPath: dest)
                    outcome.failed += 1
                    print("[PosterBoard] verify failed for \(destName) (\(destCount) of \(sourceCount) files) — partial copy removed")
                    continue
                }
                outcome.written += 1
                outcome.newReceipts.append(Self.receipt(ext: ext, destName: destName, version: version, sourcePackage: staged.packageName))
                print("[PosterBoard] imported \(destName) (\(ext), \(destCount) file(s))")
            }
        }

        if outcome.written > 0, outcome.failed == 0 {
            outcome.message = "Imported \(outcome.written) wallpaper(s) from \(staged.packageName)."
        } else if outcome.written > 0 {
            outcome.message = "Imported \(outcome.written) wallpaper(s) from \(staged.packageName) — \(outcome.failed) could not be written (details in the Log)."
        } else {
            outcome.message = "Import failed — none of the \(total) descriptor(s) in \(staged.packageName) could be written. Nothing was imported."
        }
        return outcome
    }

    // MARK: Delete

    /// Delete one wallpaper this app imported: its descriptor
    /// folder is removed under a fresh grant and its record
    /// is dropped. Descriptors the app did not import are
    /// never offered here and never touched.
    func delete(receipt: PosterBoardReceipt, completion: @escaping (Bool) -> Void) {
        guard let containerPath, !isBusy else {
            completion(false)
            return
        }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            var ok = false
            var message = ""
            let handle = consumeExtension(containerPath)
            print("[PosterBoard] grant for delete -> \(handle)")
            if handle <= 0 {
                message = "The sandbox extension for the PosterBoard container was refused (code \(handle)). Nothing was deleted."
            } else {
                let target = (containerPath as NSString).appendingPathComponent(receipt.storeRelativePath)
                if fm.fileExists(atPath: target) {
                    do {
                        try fm.removeItem(atPath: target)
                        ok = !fm.fileExists(atPath: target)
                        message = ok
                            ? "Deleted the wallpaper from \(receipt.sourcePackage)."
                            : "Deleting \(receipt.descriptorUUID) could not be verified."
                        print("[PosterBoard] delete \(target) -> \(ok ? "ok" : "unverified")")
                    } catch {
                        message = "Deleting \(receipt.descriptorUUID) failed: \(error.localizedDescription)"
                        print("[PosterBoard] delete failed for \(target): \(error)")
                    }
                } else {
                    ok = true
                    message = "That wallpaper was already gone — its import record was removed."
                    print("[PosterBoard] delete target already gone: \(target)")
                }
                releaseExtension(handle)
            }
            DispatchQueue.main.async {
                self.isBusy = false
                self.lastResult = message
                if ok {
                    self.receipts.removeAll { $0.id == receipt.id }
                    self.saveReceipts()
                    AppDataManager.shared.invalidateScanCache()
                    self.refreshStatus()
                }
                completion(ok)
            }
        }
    }

    // MARK: Package layout (mond's find_descriptors)

    /// Find descriptor folders inside an extracted package.
    /// Returns extension id → descriptor folder URLs, using
    /// mond's layout rules: a "container" mirror layout, loose
    /// descriptor(s) / video-descriptor(s) folders, or a deep
    /// search for descriptor containers and for folders that
    /// hold a descriptor identifier file.
    ///
    /// With includeMercury (the Flake method only) two more
    /// layouts are found, ported from Flake's mercuryhelper:
    /// a top-level com.apple.MercuryPoster folder holding a
    /// descriptors folder, and — in the deep search — any
    /// "descriptors" folder whose path runs through
    /// com.apple.MercuryPoster. Flake's descriptorhelper flow
    /// (loose descriptors + identifier randomization) is NOT
    /// ported: the current code already does exactly that.
    private static func findDescriptors(in root: URL, includeMercury: Bool = false) -> [String: [URL]] {
        let fm = FileManager.default
        var result: [String: [URL]] = [:]
        guard let top = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) else {
            return result
        }

        // Container layout: <root>/container/Library/…/PRBPoster
        // ExtensionDataStore/<version>/Extensions/<ext>/descriptors
        if let containerDir = top.first(where: { $0.lastPathComponent.lowercased() == "container" }) {
            let storeDir = containerDir
                .appendingPathComponent("Library")
                .appendingPathComponent("Application Support")
                .appendingPathComponent("PRBPosterExtensionDataStore")
            if let versions = try? fm.contentsOfDirectory(at: storeDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
                for versionDir in versions where isNumericName(versionDir.lastPathComponent) {
                    let extRoot = versionDir.appendingPathComponent("Extensions")
                    guard let exts = try? fm.contentsOfDirectory(at: extRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { continue }
                    for extDir in exts {
                        let descriptors = extDir.appendingPathComponent("descriptors")
                        if fm.fileExists(atPath: descriptors.path) {
                            result[extDir.lastPathComponent, default: []].append(contentsOf: descriptorFolders(in: descriptors))
                        }
                    }
                }
            }
            if !result.isEmpty { return result }
        }

        for dir in top {
            switch dir.lastPathComponent.lowercased() {
            case "video-descriptor", "video-descriptors":
                result[photosExtension, default: []].append(contentsOf: descriptorFolders(in: dir))
            case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors":
                result[collectionsExtension, default: []].append(contentsOf: descriptorFolders(in: dir))
            default:
                continue
            }
        }
        // Flake's mercuryhelper: a top-level
        // com.apple.MercuryPoster folder holding a descriptors
        // folder. (Flake only looks for Mercury inside a
        // container layout or this loose folder — the deep
        // search below is the same idea for packages that bury
        // it deeper.)
        if includeMercury,
           let mercuryDir = top.first(where: { $0.lastPathComponent.lowercased() == mercuryExtension.lowercased() }),
           let mercuryChildren = try? fm.contentsOfDirectory(at: mercuryDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles),
           let mercuryDescriptors = mercuryChildren.first(where: { $0.lastPathComponent.lowercased() == "descriptors" }) {
            result[mercuryExtension, default: []].append(contentsOf: descriptorFolders(in: mercuryDescriptors))
        }
        if !result.isEmpty { return result }

        // The package root itself can be one bare descriptor.
        if isDescriptor(root) {
            result[collectionsExtension, default: []].append(root)
            return result
        }

        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let dir as URL in enumerator {
                guard dir.lastPathComponent != "__MACOSX",
                      (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                // Flake's mercuryhelper search, exactly: a
                // "descriptors" folder whose path runs through
                // com.apple.MercuryPoster. Checked first, so a
                // Mercury descriptor is never misread as a
                // Collections one — its path contains the
                // MercuryPoster container too.
                if includeMercury, dir.path.lowercased().contains("com.apple.mercuryposter") {
                    if isDescriptorContainer(dir) {
                        result[mercuryExtension, default: []].append(contentsOf: descriptorFolders(in: dir))
                    } else if isDescriptor(dir) {
                        result[mercuryExtension, default: []].append(dir)
                    }
                    continue
                }
                if isDescriptorContainer(dir) {
                    let ext = dir.lastPathComponent.lowercased().hasPrefix("video") ? photosExtension : collectionsExtension
                    result[ext, default: []].append(contentsOf: descriptorFolders(in: dir))
                } else if isDescriptor(dir) {
                    let ext = dir.lastPathComponent.lowercased().hasPrefix("video") ? photosExtension : collectionsExtension
                    result[ext, default: []].append(dir)
                }
            }
        }

        // De-duplicate: the deep search can meet the same
        // folder twice (once through its container folder,
        // once directly), and importing it twice would create
        // two copies of one wallpaper.
        var seen = Set<String>()
        for ext in Array(result.keys) {
            result[ext] = result[ext]?.filter { seen.insert($0.standardizedFileURL.path).inserted }
        }
        return result
    }

    private static func descriptorFolders(in dir: URL) -> [URL] {
        guard let children = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) else {
            return []
        }
        return children.filter { child in
            child.lastPathComponent != "__MACOSX"
                && (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }
    }

    private static func isDescriptorContainer(_ dir: URL) -> Bool {
        switch dir.lastPathComponent.lowercased() {
        case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors",
             "video-descriptor", "video-descriptors":
            return true
        default:
            return false
        }
    }

    private static func isDescriptor(_ dir: URL) -> Bool {
        guard let children = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else {
            return false
        }
        return children.contains { $0.lastPathComponent == "com.apple.posterkit.provider.descriptor.identifier" }
    }

    private static func isNumericName(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isNumber }
    }

    // MARK: Identifier randomization (mond's randomize_id)

    /// Give the descriptor a fresh internal identifier so it
    /// cannot clash with an existing wallpaper: the identifier
    /// file gets the new number as text, and the two plists
    /// that carry the identifier get the same value.
    private static func randomizeIdentifier(in folder: URL) {
        let newID = Int.random(in: 9999...99999)
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        for case let file as URL in enumerator {
            switch file.lastPathComponent.lowercased() {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try? String(newID).data(using: .utf8)?.write(to: file)
            case "com.apple.posterkit.provider.contents.userinfo":
                setPlistValue(key: "wallpaperRepresentingIdentifier", value: newID, at: file)
            case "wallpaper.plist":
                setPlistValue(key: "identifier", value: newID, at: file)
            default:
                break
            }
        }
        print("[PosterBoard] randomized the identifier of \(folder.lastPathComponent) to \(newID)")
    }

    private static func setPlistValue(key: String, value: Any, at file: URL) {
        let fm = FileManager.default
        guard let data = fm.contents(atPath: file.path),
              var plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else { return }
        plist[key] = value
        guard let updated = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
        try? updated.write(to: file)
    }

    /// Recursive regular-file count, used to verify a copied
    /// descriptor arrived complete.
    private static func recursiveFileCount(_ url: URL) -> Int {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: []) else {
            return 0
        }
        var count = 0
        for case let file as URL in enumerator {
            if (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                count += 1
            }
        }
        return count
    }
}
