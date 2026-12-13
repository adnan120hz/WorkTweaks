import Foundation
import Combine
import Compression
import AirliftFFI

// MARK: - Deploy (targeted file replacement packages)
//
// A Deploy package replaces files inside exactly ONE app,
// addressed the way the user's spec defines it:
//
//   - Bundle ID — which app may be touched (for AppGroup
//     scope, the App Group identifier instead).
//   - Scope — "Application", "AppGroup" or "InternalDaemon":
//     which container family the identifier is resolved in.
//   - Relative paths — where each payload file goes inside
//     the resolved container. Never absolute, never with a
//     ".." component, so a package cannot escape its target
//     container or touch another app.
//
// Resolution and execution follow the chosen DeployMethod
// (see the enum below). Normal and Airlift are 100% the
// v8.0 flow: identification reuses the App Data machinery
// (Application scope matches the pathleak scan's containers
// by xattr bundle id, then direct pathleak enumeration of
// the root; AppGroup/InternalDaemon enumerate their roots
// with wtPathleakChildren and match by xattr identifier or
// directory name; Airlift adds the tunnel lookup last for
// Application targets), and the local grant is
// consumeExtension. WorkFile is the added direct-deploy
// method only: identify the target by bundle ID from the
// official app list (wtResolveContainerByIdentifier, the
// Normal scan's identification), falling back to the
// BlobSwap + metadata-plist container scan, then deploy
// — no browsing. Every
// replaced file is first copied into the app's backup store
// (DeployBackups/<timestamp>-<bundleID>/ in our App Group
// container, mirroring relative paths) together with a
// receipt.json, so Deploy History can restore it. Existing
// files are written in place (truncate + write, the same
// lesson as every other writer in this app); new files are
// created directly. Every step logs with a [Deploy] prefix.

// MARK: Package model

struct DeployError: Error {
    let message: String
}

struct LoadedDeployFile {
    /// Canonical relative path inside the target container.
    let relativePath: String
    /// Where the payload lived inside the package.
    let source: String
    let data: Data
}

struct LoadedDeployPackage {
    let bundleID: String
    /// "Application" | "AppGroup" | "InternalDaemon"
    let scope: String
    let name: String?
    let files: [LoadedDeployFile]
}

// MARK: Receipts

struct DeployReceiptFile: Codable {
    var path: String
    var existedBefore: Bool
    var size: Int
    var status: String
}

struct DeployReceipt: Codable {
    var name: String?
    var bundleID: String
    var scope: String
    var containerPath: String
    var timestamp: String
    var files: [DeployReceiptFile]
    /// True when the deploy ran via Airlift on a device where
    /// the target container could not be read first (iOS 17/18:
    /// no sandbox-extension grant and no FFI read primitive),
    /// so files it replaced were NOT backed up. Restore refuses
    /// such a receipt — it cannot know what the originals were.
    /// Defaults to false so receipts written before v8.0 decode.
    var backupUnavailable: Bool = false
    /// DeployMethod raw value that ran this deploy
    /// ("normal" / "workFile" / "airlift"). Empty for
    /// receipts written before the method choice existed
    /// (those restore the v8.0 way). Restore uses it so a
    /// WorkFile receipt restores via WorkFile and a
    /// Normal/Airlift receipt restores 100% v8.0 — no silent
    /// cross-method fallback.
    var method: String = ""
}

struct DeployHistoryEntry: Identifiable {
    let folderName: String
    let folderURL: URL
    let receipt: DeployReceipt
    var id: String { folderName }
}

// MARK: Run results

struct DeployRunLine: Identifiable {
    let id = UUID()
    let path: String
    let ok: Bool
    let message: String
}

struct DeployRunResult {
    let lines: [DeployRunLine]
    let receiptFolderName: String?
    /// WTLang keys for honest caveats the result card renders
    /// translated (e.g. Airlift writes that could not be
    /// verified on-device, or a missing backup). Empty for a
    /// plain Normal deploy.
    var noteKeys: [String] = []
    var succeeded: Int { lines.filter(\.ok).count }
    var failed: Int { lines.count - succeeded }
}

// MARK: - Deploy method
//
// Deploy package has three selectable methods, differing in
// how the target container is identified and granted:
//
//   - Normal (100% v8.0): identification via the App Data
//     scan / direct pathleak enumeration (see header),
//     execution grant via consumeExtension (SandboxBridge,
//     the worse_query sandbox-extension grant), held for
//     the whole deploy and released after.
//   - WorkFile (default): direct deploy only, no browsing.
//     Identification by bundle ID from the official app
//     list first (no grant, no plist read — the metadata
//     plist will not read on iOS 27.3 beta 1, which left
//     the old scan staring at bare UUID folders), then
//     the BlobSwap root grant + MCMMetadataIdentifier
//     metadata-plist scan as fallback; execution grant
//     via WFBlobSwap.grantBlocking.
//   - Airlift (100% v8.0): the same identification as
//     Normal, then the tunnel lookup for Application
//     targets the local scan/enumeration cannot find; the
//     backup/verify grant is consumeExtension exactly as
//     v8.0, and the file writes go through the Airlift
//     exploit (al_exploit_write_dir) over the pairing + VPN
//     tunnel, so it works on iOS 17/18/26/27 (iOS 27 capped
//     at 27.2 beta 2) where worse_query does not.
//
// Which method is offered is SupportInfo's gate (Normal and
// Airlift), not this enum; WorkFile is offered broadly —
// BlobSwap is not proven on every build, and its row says so.
// The choice persists in UserDefaults (wt.deployMethod) and
// defaults to WorkFile. Quota: WorkFile is a local deploy
// like Normal, so it burns the Normal quota; Airlift burns
// the Airlift quota (see DeployView).

enum DeployMethod: String, CaseIterable, Identifiable {
    case normal
    case workFile
    case airlift

    var id: String { rawValue }

    /// English name for Log lines and error messages.
    var logName: String {
        switch self {
        case .normal: return "Normal Method"
        case .workFile: return "WorkFile Method"
        case .airlift: return "Airlift Method"
        }
    }

    /// True for the two on-device methods (Normal, WorkFile);
    /// Airlift writes over the tunnel instead.
    var isLocal: Bool { self != .airlift }

    static let defaultsKey = "wt.deployMethod"

    /// The persisted choice, or WorkFile when none was saved
    /// yet (the default preserves current behaviour).
    static func persistedOrDefault() -> DeployMethod {
        UserDefaults.standard.string(forKey: defaultsKey)
            .flatMap(DeployMethod.init(rawValue:)) ?? .workFile
    }

    func persist() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }
}

// MARK: - Deploy stage (staged loading status)
//
// The honest phase the Deploy screen shows while a package
// installs: Pending → Scanning container → Backing up →
// Writing → Verifying → Done, or Failed with the reason in
// resolveError / lastResult. Transitions are set by the
// code that actually does each phase (resolveTarget,
// performDeploy, performDeployViaAirlift) — never by a
// timer — so the status cannot claim progress that has not
// happened. `idle` means no package is in flight and the
// status card stays hidden.

enum DeployStage: Equatable {
    case idle
    case pending
    case scanning
    case backingUp
    case writing
    case verifying
    case done
    case failed

    /// English source string; translated through tr().
    var titleKey: String {
        switch self {
        case .idle, .pending: return "Pending"
        case .scanning: return "Scanning container"
        case .backingUp: return "Backing up"
        case .writing: return "Writing"
        case .verifying: return "Verifying"
        case .done: return "Done"
        case .failed: return "Failed"
        }
    }

    /// The phases the status card lists, in order. Failed
    /// replaces Done as the terminal row.
    static let listedPhases: [DeployStage] = [.pending, .scanning, .backingUp, .writing, .verifying, .done]

    var isTerminal: Bool { self == .done || self == .failed }
    var isActive: Bool { self != .idle && !isTerminal }
}

// MARK: - Manager

final class DeployManager: ObservableObject {
    static let scopes = ["Application", "AppGroup", "InternalDaemon"]

    @Published var isResolving = false
    @Published var resolvedContainerPath: String?
    /// WTLang key (with %@ placeholders) for the last resolve
    /// failure; `resolveErrorArgs` holds its arguments, so the
    /// view can translate it (the manager has no lang store).
    @Published var resolveError: String?
    @Published var resolveErrorArgs: [String] = []

    @Published var isDeploying = false
    @Published var lastResult: DeployRunResult?

    /// Staged loading status for the Deploy screen (see
    /// DeployStage). `stageDetailKey`/`stageDetailArgs` carry
    /// an optional honest sub-status line (WTLang key +
    /// arguments, same pattern as resolveError).
    @Published var stage: DeployStage = .idle
    @Published var stageDetailKey: String?
    @Published var stageDetailArgs: [String] = []

    /// Set the stage from any queue; the published values
    /// always land on the main queue.
    func setStage(_ newStage: DeployStage, detailKey: String? = nil, detailArgs: [String] = []) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stage = newStage
            self.stageDetailKey = detailKey
            self.stageDetailArgs = detailArgs
        }
    }

    @Published var isRestoring = false
    @Published var restoreResult: DeployRunResult?

    // MARK: Package loading

    /// Load and fully validate a package picked by the user:
    /// a folder, or a `.zip` / `.deploy` archive. On any
    /// validation failure the whole package is rejected and
    /// nothing is ever written.
    static func loadPackage(from url: URL) -> Result<LoadedDeployPackage, DeployError> {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .failure(DeployError(message: "The picked item could not be found."))
        }

        let entries: [String: Data]
        if isDirectory.boolValue {
            switch readFolder(url) {
            case .failure(let error): return .failure(error)
            case .success(let dict): entries = dict
            }
        } else {
            guard let data = try? Data(contentsOf: url) else {
                return .failure(DeployError(message: "The picked file could not be read."))
            }
            switch zipEntries(from: data) {
            case .failure(let error): return .failure(error)
            case .success(let dict): entries = dict
            }
        }
        return buildPackage(entries: entries)
    }

    private static func readFolder(_ root: URL) -> Result<[String: Data], DeployError> {
        let base = root.standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return .failure(DeployError(message: "The picked folder could not be opened."))
        }
        var entries: [String: Data] = [:]
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let path = fileURL.standardizedFileURL.path
            guard path.hasPrefix(base.path + "/") else { continue }
            let relative = String(path.dropFirst(base.path.count + 1))
            guard let data = try? Data(contentsOf: fileURL) else {
                return .failure(DeployError(message: "A file in the folder could not be read: \(relative)"))
            }
            entries[normalizePackagePath(relative)] = data
        }
        return .success(entries)
    }

    private static func buildPackage(entries rawEntries: [String: Data]) -> Result<LoadedDeployPackage, DeployError> {
        // Drop archive noise (Finder metadata) before lookup.
        var entries: [String: Data] = [:]
        for (key, value) in rawEntries {
            if key.hasPrefix("__MACOSX/") { continue }
            if (key as NSString).lastPathComponent == ".DS_Store" { continue }
            entries[key] = value
        }

        guard let manifestData = entries["manifest.json"] else {
            return .failure(DeployError(message: "manifest.json is missing at the top level of the package."))
        }
        let parsed = try? JSONSerialization.jsonObject(with: manifestData)
        guard let manifest = parsed as? [String: Any] else {
            return .failure(DeployError(message: "manifest.json is not a valid JSON object."))
        }

        let bundleID = (manifest["bundleID"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else {
            return .failure(DeployError(message: "The manifest's bundleID is empty — a Deploy package must name exactly one target app."))
        }
        guard !bundleID.contains("/") && !bundleID.contains("..") else {
            return .failure(DeployError(message: "The manifest's bundleID is not a valid identifier: \(bundleID)"))
        }

        let scope = (manifest["scope"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard scopes.contains(scope) else {
            return .failure(DeployError(message: "The manifest's scope is unknown: \"\(scope)\" — it must be Application, AppGroup or InternalDaemon."))
        }

        // File list: the "files" array, or the single-file
        // shorthand ("relativePath" + "file").
        var specs: [(path: String, source: String)] = []
        if let files = manifest["files"] as? [[String: Any]] {
            for entry in files {
                guard let path = entry["path"] as? String, let source = entry["source"] as? String else {
                    return .failure(DeployError(message: "Every entry in the manifest's files list needs both a \"path\" and a \"source\"."))
                }
                specs.append((path, source))
            }
        } else if let relativePath = manifest["relativePath"] as? String,
                  let file = manifest["file"] as? String {
            specs.append((relativePath, file))
        }
        guard !specs.isEmpty else {
            return .failure(DeployError(message: "The manifest lists no files — nothing to deploy."))
        }

        var files: [LoadedDeployFile] = []
        for spec in specs {
            guard let relativePath = cleanRelativePath(spec.path) else {
                return .failure(DeployError(message: "Invalid target path in the manifest: \"\(spec.path)\" — target paths must be relative, non-empty and contain no \"..\" component."))
            }
            let sourceKey = normalizePackagePath(spec.source)
            guard let data = entries[sourceKey] else {
                return .failure(DeployError(message: "The payload file \"\(spec.source)\" is missing from the package."))
            }
            files.append(LoadedDeployFile(relativePath: relativePath, source: spec.source, data: data))
        }

        let name = (manifest["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        print("[Deploy] package loaded: \(name ?? bundleID) — \(bundleID), scope \(scope), \(files.count) file(s)")
        return .success(LoadedDeployPackage(bundleID: bundleID, scope: scope, name: name, files: files))
    }

    /// Package-side path normalization: forward slashes, no
    /// leading "./" or "/", so manifest sources match the
    /// entry keys from both zip archives and folders.
    private static func normalizePackagePath(_ path: String) -> String {
        var result = path.replacingOccurrences(of: "\\", with: "/")
        while result.hasPrefix("./") { result = String(result.dropFirst(2)) }
        while result.hasPrefix("/") { result = String(result.dropFirst()) }
        return result
    }

    /// Validate + canonicalize a manifest target path. Nil
    /// when the path is absolute, empty, or contains a ".."
    /// component — such a package is rejected as a whole.
    /// Internal (not private) so the package builder can
    /// validate destination paths with these exact rules
    /// while the user types.
    static func cleanRelativePath(_ path: String) -> String? {
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        guard !normalized.hasPrefix("/") else { return nil }
        var components: [String] = []
        for component in normalized.split(separator: "/", omittingEmptySubsequences: true) {
            if component == ".." { return nil }
            if component == "." { continue }
            components.append(String(component))
        }
        guard !components.isEmpty else { return nil }
        return components.joined(separator: "/")
    }

    // MARK: Minimal ZIP reader (read-only)

    /// Stored + deflate entries only. Encryption, ZIP64 and
    /// other compression methods are honest errors naming the
    /// limitation — they are never silently mishandled.
    static func zipEntries(from data: Data) -> Result<[String: Data], DeployError> {
        let bytes = [UInt8](data)
        func u16(_ offset: Int) -> Int {
            Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        }
        func u32(_ offset: Int) -> Int {
            Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8) | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
        }
        guard bytes.count >= 22 else {
            return .failure(DeployError(message: "The file is too small to be a ZIP archive."))
        }

        // End of central directory: search the tail window
        // (the record is 22 bytes plus an optional comment).
        var eocd = -1
        var i = bytes.count - 22
        let windowStart = max(0, bytes.count - 65_558)
        while i >= windowStart {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else {
            return .failure(DeployError(message: "No ZIP end-of-central-directory record was found — this is not a ZIP archive."))
        }
        let entryCount = u16(eocd + 10)
        let cdSize = u32(eocd + 12)
        let cdOffset = u32(eocd + 16)
        if entryCount == 0xFFFF || cdSize == 0xFFFF_FFFF || cdOffset == 0xFFFF_FFFF {
            return .failure(DeployError(message: "ZIP64 archives are not supported."))
        }

        var result: [String: Data] = [:]
        var p = cdOffset
        for _ in 0..<entryCount {
            guard p + 46 <= bytes.count, u32(p) == 0x0201_4B50 else {
                return .failure(DeployError(message: "The archive's central directory is damaged."))
            }
            let flags = u16(p + 8)
            let method = u16(p + 10)
            let compSize = u32(p + 20)
            let uncompSize = u32(p + 24)
            let nameLength = u16(p + 28)
            let extraLength = u16(p + 30)
            let commentLength = u16(p + 32)
            let localOffset = u32(p + 42)
            guard p + 46 + nameLength <= bytes.count else {
                return .failure(DeployError(message: "The archive's central directory is damaged."))
            }
            let name = String(bytes: bytes[(p + 46)..<(p + 46 + nameLength)], encoding: .utf8) ?? ""
            p += 46 + nameLength + extraLength + commentLength

            if name.hasSuffix("/") { continue } // directory entry
            if flags & 0x1 != 0 {
                return .failure(DeployError(message: "Encrypted archives are not supported (entry \"\(name)\")."))
            }
            if compSize == 0xFFFF_FFFF || uncompSize == 0xFFFF_FFFF {
                return .failure(DeployError(message: "ZIP64 archives are not supported (entry \"\(name)\")."))
            }
            guard uncompSize <= 268_435_456 else {
                return .failure(DeployError(message: "The entry \"\(name)\" is too large (\(uncompSize) bytes)."))
            }
            guard localOffset + 30 <= bytes.count, u32(localOffset) == 0x0403_4B50 else {
                return .failure(DeployError(message: "The archive's local header for \"\(name)\" is damaged."))
            }
            let localNameLength = u16(localOffset + 26)
            let localExtraLength = u16(localOffset + 28)
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compSize <= bytes.count else {
                return .failure(DeployError(message: "The archive's data for \"\(name)\" is truncated."))
            }
            let compressed = Data(bytes[dataStart..<(dataStart + compSize)])
            switch method {
            case 0:
                guard compressed.count == uncompSize else {
                    return .failure(DeployError(message: "The stored entry \"\(name)\" has a size mismatch."))
                }
                result[normalizePackagePath(name)] = compressed
            case 8:
                guard let inflated = inflate(compressed, expectedSize: uncompSize) else {
                    return .failure(DeployError(message: "The deflated entry \"\(name)\" could not be decompressed."))
                }
                result[normalizePackagePath(name)] = inflated
            default:
                return .failure(DeployError(message: "Unsupported compression method \(method) for \"\(name)\" — only stored and deflated entries are supported."))
            }
        }
        return .success(result)
    }

    /// ZIP deflate is a raw deflate stream, which is what the
    /// Compression framework's COMPRESSION_ZLIB decoder reads.
    private static func inflate(_ compressed: Data, expectedSize: Int) -> Data? {
        if expectedSize == 0 { return Data() }
        guard !compressed.isEmpty else { return nil }
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: expectedSize)
        defer { dst.deallocate() }
        let written = compressed.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            return compression_decode_buffer(
                dst, expectedSize,
                base.assumingMemoryBound(to: UInt8.self), compressed.count,
                nil, COMPRESSION_ZLIB
            )
        }
        guard written == expectedSize else { return nil }
        return Data(bytes: dst, count: written)
    }

    // MARK: Backup store

    /// The Deploy backup store: DeployBackups/ inside our own
    /// App Group container. Nil when the group container does
    /// not resolve — deploys then honestly refuse to run,
    /// because replacing files without a backup is not offered.
    static func storeRootURL() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroupResolver.resolvedGroup) else {
            print("[Deploy] App Group container unavailable — no backup store.")
            return nil
        }
        return groupURL.appendingPathComponent("DeployBackups", isDirectory: true)
    }

    private static func timestampStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    // MARK: Resolution

    /// WorkFile container root for a manifest scope
    /// (/private spelling BlobSwap requires). Normal/Airlift
    /// use the v8.0 /var roots in identifyContainer.
    static func containerRoot(forScope scope: String) -> String {
        switch scope {
        case "Application":
            return "/private/var/mobile/Containers/Data/Application"
        case "AppGroup":
            return "/private/var/mobile/Containers/Shared/AppGroup"
        default:
            return "/private/var/mobile/Containers/Data/System"
        }
    }

    /// WorkFile scan roots for a scope, primary first.
    /// WorkFile's original identification scanned BOTH the
    /// Application root and the AppGroup root for every
    /// target; the deploy adaptation keeps that (adjusted
    /// to the manifest scope: the scope's own root first,
    /// the other container families as fallback), so a
    /// package whose scope and identifier disagree about
    /// the family still finds its named target instead of
    /// reporting "not found" from the one root it looked in.
    static func containerRoots(forScope scope: String) -> [String] {
        let application = "/private/var/mobile/Containers/Data/Application"
        let appGroup = "/private/var/mobile/Containers/Shared/AppGroup"
        let system = "/private/var/mobile/Containers/Data/System"
        switch scope {
        case "Application":
            return [application, appGroup]
        case "AppGroup":
            return [appGroup, application]
        default:
            return [system, application, appGroup]
        }
    }

    /// Identify a container with the chosen method.
    /// WorkFile: BlobSwap + metadata-plist scan (findContainer).
    /// Normal / Airlift: 100% v8.0 — Application scope matches
    /// the App Data scan results (exact, then the unique
    /// team-suffixed identifier), else direct pathleak
    /// enumeration of the Application root; AppGroup /
    /// InternalDaemon enumerate their roots with pathleak and
    /// match by xattr identifier or directory name
    /// (findContainerV8). Airlift's tunnel lookup is layered
    /// on top by resolveTarget, as in v8.0. Blocks;
    /// background queue only (the scan-match fast path in
    /// resolveTarget is the v8.0 synchronous return).
    static func identifyContainer(scope: String, identifier: String, method: DeployMethod, containers: [AppContainer] = []) -> String? {
        switch method {
        case .workFile:
            return findContainerWorkFile(scope: scope, identifier: identifier).path
        case .normal, .airlift:
            if scope == "Application" {
                if let match = containers.first(where: { $0.bundleID == identifier }) {
                    return match.path
                }
                let prefixed = containers.filter { $0.bundleID.hasPrefix(identifier + ".") }
                if prefixed.count == 1, let match = prefixed.first {
                    return match.path
                }
                return findContainerV8(root: AppDataManager.rootPath, identifier: identifier)
            }
            let root = scope == "AppGroup"
                ? "/var/mobile/Containers/Shared/AppGroup"
                : "/var/mobile/Containers/Data/System"
            return findContainerV8(root: root, identifier: identifier)
        }
    }

    /// The v8.0 container match, verbatim: enumerate `root`
    /// with the fork's pathleak helper and match by directory
    /// name or by the xattr identifier read. Shared by
    /// Normal/Airlift resolution and v8.0 restore
    /// re-resolution. Off-main-thread only — the pathleak
    /// scan reads inodes one by one.
    static func findContainerV8(root: String, identifier: String) -> String? {
        // Stage 1: identify by bundle ID / group identifier
        // from the official app list — the same system as
        // the App Data Normal scan and WorkFile. The old
        // enumeration below names containers by xattr /
        // metadata plist, both dead on iOS 27.3 beta 1, so
        // it returned bare UUID folders and never matched;
        // it stays as the fallback for containers the app
        // list does not know (System scope included — the
        // list has no daemon containers, so that root skips
        // this stage entirely).
        let scope: String?
        if root.contains("Containers/Data/Application") {
            scope = "Application"
        } else if root.contains("Containers/Shared/AppGroup") {
            scope = "AppGroup"
        } else {
            scope = nil
        }
        if let scope {
            let lookup = wtResolveContainerByIdentifier(identifier: identifier, scope: scope)
            print("[Deploy] container lookup for \(identifier) (scope \(scope)): \(lookup.stage)")
            if let path = lookup.path {
                return path
            }
            print("[Deploy] app-list lookup missed for \(identifier) — falling back to pathleak enumeration of \(root)")
        }
        let children = wtPathleakChildren(root) ?? []
        for child in children {
            if (child as NSString).lastPathComponent == identifier {
                return child
            }
            if wtContainerIdentifier(atPath: child) == identifier {
                return child
            }
        }
        return nil
    }

    /// Resolve the manifest's identifier to a live container
    /// with the chosen method. Normal/Airlift are 100% v8.0:
    /// Application scope matches the App Data scan first
    /// (synchronous, as v8.0), then direct pathleak
    /// enumeration; Airlift then tries the tunnel lookup
    /// (al_find_app_container) for Application targets only —
    /// AppGroup and InternalDaemon have no FFI resolver, so
    /// they stay local-scan only even via Airlift. WorkFile
    /// scans containers itself (BlobSwap + metadata plist)
    /// and deploys directly — no browsing, no App Data scan.
    /// A failure is an honest error naming the method — no
    /// silent switch to another method.
    func resolveTarget(package: LoadedDeployPackage, containers: [AppContainer], method: DeployMethod) {
        resolvedContainerPath = nil
        resolveError = nil
        resolveErrorArgs = []
        // Staged status: Pending the moment the package is
        // presented, Scanning while identification runs.
        stage = .pending
        stageDetailKey = nil
        stageDetailArgs = []

        // v8.0 fast path (Normal/Airlift, Application scope):
        // exact scan match, then the unique team-suffixed
        // identifier (the WorkTweaks container itself:
        // cc.forcequit.worse-query.<TEAMID>).
        if method != .workFile, package.scope == "Application" {
            if let match = containers.first(where: { $0.bundleID == package.bundleID }) {
                resolvedContainerPath = match.path
                stageDetailKey = "Target found — tap Apply to continue."
                print("[Deploy] resolved \(package.bundleID) -> \(match.path)")
                return
            }
            let prefixed = containers.filter { $0.bundleID.hasPrefix(package.bundleID + ".") }
            if prefixed.count == 1, let match = prefixed.first {
                resolvedContainerPath = match.path
                stageDetailKey = "Target found — tap Apply to continue."
                print("[Deploy] resolved \(package.bundleID) -> \(match.path) (team-suffixed identifier)")
                return
            }
            print("[Deploy] no scan match for \(package.bundleID) — enumerating the Application containers root directly…")
        }

        let root = Self.containerRoot(forScope: package.scope)
        isResolving = true
        stage = .scanning
        print("[Deploy][\(method.logName)] resolving \(package.bundleID) (scope \(package.scope), root \(root))…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // WorkFile identification reports WHY it failed
            // (grant refused vs listed-but-no-match vs
            // metadata unreadable) so the error can name the
            // step that broke; Normal/Airlift keep the v8.0
            // path and messages untouched.
            var workFileFailure: WorkFileScanFailure?
            var found: String?
            if method == .workFile {
                let scan = Self.findContainerWorkFile(scope: package.scope, identifier: package.bundleID)
                found = scan.path
                workFileFailure = scan.failure
            } else {
                found = Self.identifyContainer(scope: package.scope, identifier: package.bundleID, method: method, containers: containers)
            }
            if found == nil, method == .airlift, package.scope == "Application" {
                // Local enumeration failed (expected on
                // iOS 17/18, where there is no escape to
                // enumerate with): ask the tunnel (v8.0).
                print("[Deploy] direct enumeration found nothing for \(package.bundleID) — trying the Airlift tunnel lookup…")
                found = Self.findContainerViaAirlift(bundleID: package.bundleID)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isResolving = false
                if let found {
                    self.resolvedContainerPath = found
                    // Scanning done; back to Pending — the
                    // deploy itself waits for the Apply tap.
                    self.stage = .pending
                    self.stageDetailKey = "Target found — tap Apply to continue."
                    self.stageDetailArgs = []
                    print("[Deploy][\(method.logName)] resolved \(package.bundleID) -> \(found)")
                } else if method == .workFile, let workFileFailure {
                    self.stage = .failed
                    switch workFileFailure {
                    case .grantFailed:
                        self.resolveError = "The WorkFile Method could not grant access to the containers folder (BlobSwap grant refused), so %@ could not be looked up. Nothing was deployed. Try the Normal or Airlift Method above."
                        self.resolveErrorArgs = [package.bundleID]
                    case .listedNoMatch(let listed, _):
                        self.resolveError = "Target container not found for %@ with the WorkFile Method — %@ container(s) were scanned and none matches. Is the app installed? Try switching the deploy method above (Normal or Airlift)."
                        self.resolveErrorArgs = [package.bundleID, String(listed)]
                    case .metadataUnreadable(let listed, let readable):
                        self.resolveError = "The WorkFile Method listed %@ container(s) but could only read the metadata of %@, so %@ could not be identified. Nothing was deployed. Try the Normal or Airlift Method above."
                        self.resolveErrorArgs = [String(listed), String(readable), package.bundleID]
                    case .ambiguousMatch(let count):
                        // New string, no language-file entry
                        // yet: EN + ID inline, shown as-is.
                        self.resolveError = "%@ matches %@ containers (team-suffixed identifiers), so WorkFile refuses to guess which one is the target. Nothing was deployed. / %@ cocok dengan %@ container (identifier ber-suffix team), jadi WorkFile menolak menebak mana targetnya. Tidak ada yang di-deploy."
                        self.resolveErrorArgs = [package.bundleID, String(count), package.bundleID, String(count)]
                    }
                    self.stageDetailKey = self.resolveError
                    self.stageDetailArgs = self.resolveErrorArgs
                    print("[Deploy][WorkFile] identification failed for \(package.bundleID): \(workFileFailure)")
                } else if method == .airlift, package.scope != "Application" {
                    self.stage = .failed
                    self.resolveError = "Target container not found for %@ with the Airlift Method — Airlift cannot look up %@ targets over the tunnel (only Application targets). Try switching the deploy method above (Normal or WorkFile)."
                    self.resolveErrorArgs = [package.bundleID, package.scope]
                    self.stageDetailKey = self.resolveError
                    self.stageDetailArgs = self.resolveErrorArgs
                    print("[Deploy][Airlift] no container under \(root) matches \(package.bundleID) — Airlift has no resolver for this scope")
                } else {
                    // One key per method so the method name
                    // itself translates with the sentence.
                    switch method {
                    case .normal:
                        self.resolveError = "Target container not found for %@ with the Normal Method. Try switching the deploy method above (WorkFile or Airlift)."
                    case .workFile:
                        self.resolveError = "Target container not found for %@ with the WorkFile Method. Try switching the deploy method above (Normal or Airlift)."
                    case .airlift:
                        self.resolveError = "Target container not found for %@ with the Airlift Method. Try switching the deploy method above (Normal or WorkFile)."
                    }
                    self.resolveErrorArgs = [package.bundleID]
                    self.stage = .failed
                    self.stageDetailKey = self.resolveError
                    self.stageDetailArgs = self.resolveErrorArgs
                    print("[Deploy][\(method.logName)] no container matches \(package.bundleID)")
                }
            }
        }
    }

    /// Application-scope container lookup over the Airlift
    /// tunnel (al_find_app_container). Also used by
    /// PosterBoardManager's no-scan Airlift resolution (fix
    /// round 8). A failure here is an honest nil, never a
    /// guessed path. Blocks; call only off the main thread.
    /// Nil without a pairing file.
    static func findContainerViaAirlift(bundleID: String) -> String? {
        guard PairingStore.hasPairingFile else { return nil }
        "10.7.0.1".withCString { _ = al_set_target_host($0) }
        let pairingPath = PairingController.pairingFilePath()
        var outContainer: UnsafeMutablePointer<CChar>? = nil
        var outError: UnsafeMutablePointer<CChar>? = nil
        let rc = pairingPath.withCString { pairC in
            bundleID.withCString { idC in
                al_find_app_container(pairC, idC, nil, nil, &outContainer, &outError)
            }
        }
        if let p = outError {
            print("[Deploy] Airlift container lookup error: \(String(validatingUTF8: p) ?? "rc=\(rc)")")
            al_string_free(p)
        }
        guard rc == 0, let c = outContainer else {
            if let c = outContainer { al_string_free(c) }
            return nil
        }
        let path = String(cString: c)
        al_string_free(c)
        print("[Deploy] Airlift container lookup for \(bundleID) -> \(path)")
        return path.isEmpty ? nil : path
    }

    /// Why a WorkFile identification scan failed, so the UI
    /// can say which step broke instead of one generic
    /// "not found" for every cause (the 2026-12-12 CapCut
    /// report: grant result discarded, listing failure and
    /// unreadable metadata all collapsed into that message).
    enum WorkFileScanFailure: Equatable {
        /// No root could be listed — the BlobSwap grant was
        /// refused (or the path is unsupported).
        case grantFailed
        /// Roots listed and metadata read, but no container
        /// carries the identifier.
        case listedNoMatch(listed: Int, metadataReadable: Int)
        /// Containers listed but their metadata plists would
        /// not read, even after per-container grants — the
        /// target may be among them, identification is what
        /// failed, not necessarily the target's existence.
        case metadataUnreadable(listed: Int, metadataReadable: Int)
        /// Several containers carry the identifier plus a
        /// team suffix — identification found candidates
        /// but refuses to guess between them.
        case ambiguousMatch(count: Int)
    }

    struct WorkFileScanResult {
        var path: String?
        var failure: WorkFileScanFailure?
    }

    /// WorkFile's container identification, adjusted to the
    /// deploy system (WorkFile is the base, not a verbatim
    /// copy). Stage 1 identifies the target by bundle ID /
    /// group identifier from the official app list
    /// (wtResolveContainerByIdentifier — the Normal App
    /// Data scan's system, fix 786be4b4): no grant and no
    /// plist read, so it works where the metadata plist
    /// will not read (iOS 27.3 beta 1) and the old scan
    /// only ever saw UUID folder names. Stage 2 is that
    /// original scan as the fallback for containers the
    /// app list does not know: BlobSwap-grant each
    /// container root for the
    /// scope (primary first, the other families as fallback
    /// — WorkFile originally scanned Application + AppGroup
    /// for every target), list its UUID folders, read each
    /// folder's metadata plist and match
    /// MCMMetadataIdentifier against `identifier`. Exact
    /// match wins across all roots; a plain bundle ID also
    /// matches the ONE container whose identifier is that ID
    /// plus a team suffix (this app's own container).
    ///
    /// Robustness over the verbatim port, each step logged
    /// so a device test is diagnosable from the Log alone:
    /// grant outcome per root (never discarded), containers
    /// listed / metadata readable counts per root, both
    /// metadata file names (dotted + undotted, as
    /// ContainerSupport/PosterBoardManager already try)
    /// plus any other *metadata*.plist in the container,
    /// and — when metadata would not read under the root
    /// grant (a non-recursive file-provider scope lists the
    /// root but denies the children) — a second pass that
    /// BlobSwap-grants each unreadable container itself and
    /// retries, the per-folder grant WorkFile's browser
    /// always used. The grant is a consumed sandbox
    /// extension with no release; it stays alive for the
    /// backup/write/verify that follow, and the execution
    /// grant re-grants the container itself.
    /// Blocks (grants + listing); background queue only.
    static func findContainerWorkFile(scope: String, identifier: String) -> WorkFileScanResult {
        // Stage 1: bundle ID -> container path from the
        // official app list. A hit needs no root grant and
        // no metadata read; the execution grant on the
        // container itself still runs later and can still
        // fail honestly there. A miss logs its stage and
        // falls through to the metadata scan below.
        let lookup = wtResolveContainerByIdentifier(identifier: identifier, scope: scope)
        print("[Deploy][WorkFile] container lookup for \(identifier) (scope \(scope)): \(lookup.stage)")
        if let path = lookup.path {
            return WorkFileScanResult(path: path, failure: nil)
        }
        print("[Deploy][WorkFile] app-list lookup missed for \(identifier) — falling back to the BlobSwap + metadata-plist scan")

        let roots = containerRoots(forScope: scope)
        var totalListed = 0
        var totalReadable = 0
        var anyRootListed = false
        var prefixed: [String] = []
        var unreadableContainers: [String] = []

        // Pass 1: root grant + metadata read per root.
        for root in roots {
            let outcome = WFBlobSwap.grantBlockingDetailed(path: root)
            print("[Deploy][WorkFile] scan root \(root): grant \(outcome)")
            let uuids: [String]
            do {
                uuids = try FileManager.default.contentsOfDirectory(atPath: root)
            } catch {
                let nsError = error as NSError
                print("[Deploy][WorkFile] scan root \(root): listing failed (\(nsError.domain) \(nsError.code)) after grant \(outcome)")
                continue
            }
            anyRootListed = true
            totalListed += uuids.count
            var readable = 0
            var firstError: String?
            for uuid in uuids {
                let containerPath = "\(root)/\(uuid)"
                let result = metadataIdentifier(inContainer: containerPath)
                guard let found = result.identifier else {
                    unreadableContainers.append(containerPath)
                    if firstError == nil { firstError = result.error }
                    continue
                }
                readable += 1
                if found == identifier {
                    print("[Deploy][WorkFile] scan root \(root): listed \(uuids.count), metadata readable \(readable)+, exact match \(identifier) -> \(containerPath)")
                    return WorkFileScanResult(path: containerPath, failure: nil)
                }
                if found.hasPrefix(identifier + ".") {
                    prefixed.append(containerPath)
                }
            }
            totalReadable += readable
            print("[Deploy][WorkFile] scan root \(root): listed \(uuids.count) container(s), metadata readable \(readable), unreadable \(uuids.count - readable)\(firstError.map { ", first metadata error: \($0)" } ?? ""), no exact match for \(identifier)")
        }

        // Pass 2: metadata that would not read under the root
        // grant gets a grant on the container itself, then a
        // retry. Bounded honesty: if the first three
        // per-container grants are all refused and the
        // metadata still will not read, BlobSwap itself is
        // not working on this device — stop instead of
        // granting hundreds of containers into the same wall.
        if !unreadableContainers.isEmpty {
            print("[Deploy][WorkFile] retrying \(unreadableContainers.count) unreadable container(s) with a BlobSwap grant on each container itself…")
            var consecutiveDenied = 0
            for (index, containerPath) in unreadableContainers.enumerated() {
                let outcome = WFBlobSwap.grantBlockingDetailed(path: containerPath)
                let result = metadataIdentifier(inContainer: containerPath)
                if let found = result.identifier {
                    consecutiveDenied = 0
                    totalReadable += 1
                    if found == identifier {
                        print("[Deploy][WorkFile] exact match \(identifier) -> \(containerPath) after per-container grant (retry \(index + 1)/\(unreadableContainers.count))")
                        return WorkFileScanResult(path: containerPath, failure: nil)
                    }
                    if found.hasPrefix(identifier + ".") {
                        prefixed.append(containerPath)
                    }
                } else {
                    if outcome != .granted {
                        consecutiveDenied += 1
                        if consecutiveDenied >= 3 {
                            print("[Deploy][WorkFile] per-container grants refused 3x in a row and metadata still unreadable — stopping the retry pass; BlobSwap is not granting on this device")
                            break
                        }
                    } else {
                        consecutiveDenied = 0
                    }
                }
                if (index + 1) % 25 == 0 {
                    print("[Deploy][WorkFile] metadata retry progress: \(index + 1)/\(unreadableContainers.count), readable so far \(totalReadable)")
                }
            }
            print("[Deploy][WorkFile] metadata retry done: readable \(totalReadable) of \(totalListed) listed")
        }

        if prefixed.count == 1 {
            print("[Deploy][WorkFile] \(identifier) resolved via metadata plist (team-suffixed identifier) -> \(prefixed[0])")
            return WorkFileScanResult(path: prefixed[0], failure: nil)
        }
        if prefixed.count > 1 {
            print("[Deploy][WorkFile] \(identifier) matches \(prefixed.count) team-suffixed containers — refusing to guess")
        }

        let failure: WorkFileScanFailure
        if prefixed.count > 1 {
            failure = .ambiguousMatch(count: prefixed.count)
        } else if !anyRootListed {
            failure = .grantFailed
        } else if totalReadable == 0 {
            failure = .metadataUnreadable(listed: totalListed, metadataReadable: totalReadable)
        } else if !unreadableContainers.isEmpty && totalReadable < totalListed {
            // Some metadata never read: the target could be
            // hiding in an unreadable container, so this is
            // not proof the target is absent.
            failure = .metadataUnreadable(listed: totalListed, metadataReadable: totalReadable)
        } else {
            failure = .listedNoMatch(listed: totalListed, metadataReadable: totalReadable)
        }
        print("[Deploy][WorkFile] scan failed for \(identifier) (scope \(scope)): \(failure)")
        return WorkFileScanResult(path: nil, failure: failure)
    }

    /// Read one container's identifier from its metadata
    /// plist: both known file names, then any other
    /// *metadata*.plist the container listing shows. The
    /// key is MCMMetadataIdentifier — the only key WorkFile
    /// (and this app) has ever used for it. Returns a short
    /// error description for the Log when nothing read.
    private static func metadataIdentifier(inContainer containerPath: String) -> (identifier: String?, error: String?) {
        func identifier(inPlistNamed name: String) -> (identifier: String?, error: String?) {
            let filePath = "\(containerPath)/\(name)"
            let data: Data
            do {
                data = try Data(contentsOf: URL(fileURLWithPath: filePath))
            } catch {
                let nsError = error as NSError
                return (nil, "\(name) read \(nsError.domain) \(nsError.code)")
            }
            do {
                let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                guard let dict = plist as? [String: Any],
                      let identifier = dict["MCMMetadataIdentifier"] as? String else {
                    return (nil, "\(name) has no MCMMetadataIdentifier key")
                }
                return (identifier, nil)
            } catch {
                let nsError = error as NSError
                return (nil, "\(name) parse \(nsError.domain) \(nsError.code)")
            }
        }

        let knownNames = [".com.apple.mobile_container_manager.metadata.plist",
                          "com.apple.mobile_container_manager.metadata.plist"]
        var firstError: String?
        for name in knownNames {
            let result = identifier(inPlistNamed: name)
            if let identifier = result.identifier {
                return (identifier, nil)
            }
            if firstError == nil { firstError = result.error }
        }
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: containerPath) {
            for name in entries where !knownNames.contains(name)
                && name.lowercased().contains("metadata")
                && name.lowercased().hasSuffix(".plist") {
                let result = identifier(inPlistNamed: name)
                if let identifier = result.identifier {
                    return (identifier, nil)
                }
                if firstError == nil { firstError = result.error }
            }
        }
        return (nil, firstError ?? "metadata plist unreadable")
    }

    // MARK: Execution

    /// Acquire the execution grant for one local method on a
    /// resolved container. Normal: consumeExtension (the
    /// worse_query sandbox-extension grant, SandboxBridge) —
    /// the returned release closure MUST run when the work is
    /// done. WorkFile: WFBlobSwap.grantBlocking, whose grant
    /// needs no release. Airlift never grants locally for its
    /// writes, so it returns false here. Blocks; background
    /// queue only.
    /// `code` is the consumeExtension handle/code for Normal
    /// (the v8.0 grant error names it); 0 for WorkFile, whose
    /// BlobSwap grant has no code — its failure is reported
    /// as a refused BlobSwap grant, never with a fake code.
    static func acquireLocalGrant(path: String, method: DeployMethod) -> (granted: Bool, release: () -> Void, code: Int64) {
        switch method {
        case .normal:
            let handle = consumeExtension(path)
            print("[Deploy][Normal] consumeExtension grant for \(path) -> \(handle)")
            guard handle > 0 else { return (false, {}, handle) }
            return (true, { releaseExtension(handle) }, handle)
        case .workFile:
            let granted = WFBlobSwap.grantBlocking(path: path)
            print("[Deploy][WorkFile] BlobSwap grant for \(path) -> \(granted)")
            return (granted, {}, 0)
        case .airlift:
            return (false, {}, 0)
        }
    }

    /// Local deploy (Normal or WorkFile — Airlift has its own
    /// entry point below). The grant follows the method; a
    /// grant failure is reported, never silently retried with
    /// the other method.
    func deploy(package: LoadedDeployPackage, method: DeployMethod) {
        guard let containerPath = resolvedContainerPath, !isDeploying else { return }
        isDeploying = true
        lastResult = nil
        stage = .backingUp
        stageDetailKey = nil
        stageDetailArgs = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performDeploy(package: package, containerPath: containerPath, method: method) { [weak self] stage in
                self?.setStage(stage)
            }
            DispatchQueue.main.async {
                self?.isDeploying = false
                self?.lastResult = result
                self?.stage = result.failed == 0 && result.succeeded > 0 ? .done : .failed
                if self?.stage == .failed {
                    self?.stageDetailKey = result.lines.first(where: { !$0.ok })?.message
                    self?.stageDetailArgs = []
                }
                // Container contents changed: the cached App
                // Data scan is stale, so the next App Data
                // visit rescans.
                if result.succeeded > 0 {
                    AppDataManager.shared.invalidateScanCache()
                }
            }
        }
    }

    // MARK: Deploy via Airlift
    //
    // Same package flow as Normal (manifest → resolve → backup
    // → write → receipt), but the writes go through the Airlift
    // exploit instead of the local sandbox-extension grant.
    // Files are written one parent folder at a time: each
    // group stages its files FLAT (leaf names only) and goes
    // through al_exploit_write_dir — the file-level call
    // behind the passcode flash (TelephonyUI caches) and the
    // wallet flash (.pkpass folders) — with the target set to
    // that group's parent directory inside the container. The
    // target host is pointed at the VPN gateway (10.7.0.1)
    // (10.7.0.1) first, like the wallet flash does.
    //
    // Why not one write_dir call for the whole stage dir:
    // write_dir only collects files sitting directly at the
    // top level of its source dir — it never descends into
    // subfolders — so a nested payload (every repo package)
    // staged as Library/... found zero files and failed with
    // "no valid files found in source_dir" (device-proven
    // 2026-11-28, Capcut Pro).
    //
    // Why not al_exploit_inject_folder for the whole tree:
    // inject_folder moves a whole DIRECTORY asset through
    // AirTraffic, and its FFI call returns rc=0 without ever
    // reading atc's post-FileComplete responses — a failed
    // move is invisible to the caller. On device (2026-11-28,
    // Capcut Pro, twice + retry) the move reported rc=0 yet
    // the file never landed: the destination folder (Library)
    // already exists in the target container, and a directory
    // move onto an existing non-empty directory does not
    // replace it. Only the post-write size check caught it.
    // A FILE asset move does not replace an existing file
    // either — device-proven 2026-11-29 (Capcut Pro):
    // write_dir rc=0, write rc=0, yet the size check read
    // expected 33,413 bytes, found 22,656 — the old file
    // still in place. The passcode/wallet flashes work
    // because their destinations do not exist yet. So nested
    // payloads are written file by file, grouped by parent
    // folder, and — the lesson taken from 3105 (YangJiii) —
    // an existing destination is cleared FIRST. 3105 patches
    // locally through the sandbox escape and replaces the
    // file in place with rename(2), which always overwrites
    // (YangJiiii/3105, PatchTransaction.atomicWrite: stage a
    // temp file in the same directory, then rename it over
    // the target). AirTraffic has no rename or delete
    // primitive and AFC cannot reach the target container,
    // so when the local grant exists (iOS 26/27) the
    // destination is removed locally first, after its backup
    // is safely made — then the AirTraffic move lands on a
    // path that does not exist yet, the case the exploit
    // handles. A file whose destination cannot be cleared is
    // NOT written: the original stays untouched and the
    // failure is reported honestly. No Swift caller in this
    // app uses inject_folder anymore.
    //
    // Fix 7 (2026-11-29, Capcut Pro): the fix-6 clear RAN
    // ("Airlift cleared existing file ... before writing"),
    // write_dir rc=0, write rc=0, yet the size check read
    // "expected 33,413 bytes, found no file" — the file was
    // GONE, deleted by the clear and never replaced. Root
    // cause, read from the Rust source (adnan120hz/
    // aircard-ios @ 40640c4d, rust-core/src/exploit.rs):
    // the zip, the symlink, the staging and the atc
    // handshake are all correct — the symlink
    // p0/p1/p2/link -> ../../../{target} resolves from the
    // Media root to the container dir, and stage
    // verification + AssetManifest must have passed or rc
    // would be 1 — so the failure is inside atc's move of
    // the payload asset, which fails silently: neither
    // exploit_write_batch (exploit.rs:2139) nor
    // exploit_write_single_file (exploit.rs:1867) ever reads
    // atc's post-FileComplete responses (both send
    // FileComplete, sleep 2s, drop the stream and return
    // Ok), so rc=0 proves only that messages were sent.
    // The one code-level difference from every working
    // write (passcode/wallet flashes, upstream PosterBoard)
    // is the target string itself: Deploy passed the raw
    // canonical path /private/var/mobile/Containers/...,
    // while aircard's own container lookup
    // (exploit_find_container, exploit.rs:1809-1813)
    // normalizes /private/var/ to /var/ and every working
    // container write uses that form. So the FFI now gets
    // the normalized /var/... path (local grant, backup and
    // size checks keep the canonical path), and — the real
    // proof — each target folder is gated on the FFI's own
    // canary (al_exploit_run) BEFORE anything is cleared:
    // the canary writes a file into the folder through the
    // same symlink and reads it back through the reverse
    // symlink, returning JSON with ok /
    // exactBytesRecovered. A folder the canary does not
    // confirm is never cleared and never written. And if a
    // size check still fails after a clear, the original is
    // copied back from the backup at once instead of
    // leaving the file missing (fix 6 left Capcut's cookies
    // file absent with only the receipt backup).
    //
    // HONEST LIMITS (read airlift.h — there is no read or
    // download primitive in the FFI at all):
    //   1. Backup: when the container can still be read locally
    //      (iOS 26/27 — the sandbox-extension grant works), the
    //      existing files are backed up exactly like Normal and
    //      the receipt is a normal one. When it cannot (iOS
    //      17/18 — no grant, no FFI read), the files the deploy
    //      replaces are NOT backed up: backupUnavailable is set
    //      on the receipt, the result says so, and Restore
    //      refuses that receipt rather than guessing.
    //   2. Verification: without a local grant the written files
    //      cannot be read back, so a successful exploit return
    //      (rc == 0) is reported as "Sent via Airlift", NOT as
    //      "Replaced (size)". With a grant, sizes are verified
    //      after the write and reported honestly. Before any
    //      file is cleared, each target folder is gated on the
    //      canary (al_exploit_run) — the FFI's only true
    //      verification, since write_dir's rc=0 proves only
    //      that FileComplete messages were sent.
    //   3. Hidden files (leaf starts with '.'): write_dir
    //      skips them in Rust, and inject_folder's archive
    //      walk skips them too — neither FFI path can carry
    //      them. They are reported as unsupported instead of
    //      failing with a confusing size-check error.
    //   4. al_find_app_container (used by resolution) is
    //      unproven in-app; a failed lookup is an honest error.
    //   5. A parent folder that does not exist yet in the
    //      target container cannot be created over Airlift
    //      (no mkdir primitive in the FFI) — files into a
    //      missing folder fail their size check honestly.
    //   6. Without a local grant (iOS 17/18) an existing
    //      destination file cannot be cleared first, so an
    //      Airlift overwrite may silently not land there —
    //      the canary gate still runs on those versions (it
    //      needs no grant), but per-file sizes cannot be
    //      verified without one (limit 2).
    //   7. If the canary does not confirm a folder, the exact
    //      atc-side reason is not observable from the app:
    //      the FFI never reads atc's post-FileComplete
    //      responses, and there is no read primitive to ask
    //      the device what happened. The deploy fails
    //      honestly instead of guessing.

    /// recordQuota is false only for Community installs:
    /// those burn the Community quota (recorded by the
    /// Deploy preview) instead of a subscription Airlift use.
    func deployViaAirlift(package: LoadedDeployPackage, recordQuota: Bool = true) {
        guard let containerPath = resolvedContainerPath, !isDeploying else { return }
        guard TransportGate.check().isReady else {
            lastResult = DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "Deploy via Airlift needs the pairing file and the VPN tunnel — fix the transport card above, then try again.")],
                receiptFolderName: nil
            )
            stage = .failed
            stageDetailKey = lastResult?.lines.first?.message
            stageDetailArgs = []
            return
        }
        isDeploying = true
        lastResult = nil
        stage = .backingUp
        stageDetailKey = nil
        stageDetailArgs = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performDeployViaAirlift(package: package, containerPath: containerPath) { [weak self] stage in
                self?.setStage(stage)
            }
            DispatchQueue.main.async {
                self?.isDeploying = false
                self?.lastResult = result
                self?.stage = result.failed == 0 && result.succeeded > 0 ? .done : .failed
                if self?.stage == .failed {
                    self?.stageDetailKey = result.lines.first(where: { !$0.ok })?.message
                    self?.stageDetailArgs = []
                }
                if result.succeeded > 0 {
                    AppDataManager.shared.invalidateScanCache()
                    // A successful Airlift deploy consumes one
                    // of the 2 free uses (Premium: no counting).
                    // Failures never reach this branch, so a
                    // failed attempt costs nothing. Community
                    // installs pass recordQuota: false — they
                    // burn the Community quota instead.
                    if recordQuota {
                        PremiumStore.recordAirliftDeploySuccess()
                    }
                }
            }
        }
    }

    private static func performDeployViaAirlift(package: LoadedDeployPackage, containerPath: String, onStage: @escaping (DeployStage) -> Void = { _ in }) -> DeployRunResult {
        guard let storeRoot = storeRootURL() else {
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "The App Group container is unavailable, so there is no backup store — nothing was deployed.")],
                receiptFolderName: nil
            )
        }
        let folderName = "\(timestampStamp())-\(package.bundleID.replacingOccurrences(of: "/", with: "_"))"
        let backupDir = storeRoot.appendingPathComponent(folderName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        } catch {
            print("[Deploy] Airlift: could not create the backup folder \(backupDir.path): \(error)")
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "The backup folder could not be created — nothing was deployed.")],
                receiptFolderName: nil
            )
        }

        onStage(.backingUp)
        // 1. Backup first, when the container can be read
        // locally at all. The grant is held across the whole
        // deploy so the post-write size check can use it too.
        let handle = consumeExtension(containerPath)
        let hadGrant = handle > 0
        print("[Deploy] Airlift grant for \(containerPath) -> \(handle)")
        defer { if hadGrant { releaseExtension(handle) } }
        let backupUnavailable = !hadGrant

        var existedBefore: [String: Bool] = [:]
        var backupError: [String: String] = [:]
        if hadGrant {
            for file in package.files {
                let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
                let existed = FileManager.default.fileExists(atPath: destPath)
                existedBefore[file.relativePath] = existed
                guard existed else { continue }
                let backupPath = backupDir.appendingPathComponent(file.relativePath).path
                do {
                    try FileManager.default.createDirectory(atPath: (backupPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(atPath: destPath, toPath: backupPath)
                    print("[Deploy] Airlift backed up \(file.relativePath)")
                } catch {
                    // A file whose backup failed is NOT deployed
                    // at all — overwriting it without a backup
                    // would destroy the original.
                    backupError[file.relativePath] = error.localizedDescription
                    print("[Deploy] Airlift backup failed for \(file.relativePath): \(error) — this file will not be deployed")
                }
            }
        }
        let deployableFiles = package.files.filter { backupError[$0.relativePath] == nil }

        onStage(.writing)
        // 2. Write the deployable payloads with the exploit,
        // one parent folder at a time. Files are grouped by
        // their parent directory; each group stages its files
        // FLAT (leaf names only) and goes through
        // al_exploit_write_dir with the target set to that
        // group's parent directory inside the container.
        // (See the section header for why inject_folder is
        // not used: its directory-asset move silently fails
        // when the destination folder already exists.)
        //
        // Hidden files (leaf starts with '.') cannot go
        // through either FFI path — write_dir skips them in
        // Rust — so they are set aside here and reported
        // honestly in section 3 instead of failing with a
        // confusing size-check error.
        let writableFiles = deployableFiles.filter { !($0.relativePath as NSString).lastPathComponent.hasPrefix(".") }
        let unsupportedFiles = deployableFiles.filter { ($0.relativePath as NSString).lastPathComponent.hasPrefix(".") }

        // 1a. Canary-gate each target folder BEFORE anything is
        // cleared (fix 7). write_dir's rc=0 proves only that
        // FileComplete messages were sent — the FFI never reads
        // atc's post-FileComplete responses — so a folder is
        // only written after the FFI's own canary
        // (al_exploit_run) confirms a write lands there: it
        // writes a canary file into the folder through the same
        // symlink and reads it back through the reverse symlink
        // (JSON: ok / exactBytesRecovered). A folder the canary
        // does not confirm is never cleared and never written;
        // its files fail honestly in section 3. The tunnel host
        // must be set first — the canary needs the same route
        // as the write. Grouping by parent directory happens
        // here so the write loop below reuses the groups.
        "10.7.0.1".withCString { _ = al_set_target_host($0) }
        let pairingPath = PairingController.pairingFilePath()
        var groups: [String: [LoadedDeployFile]] = [:]
        for file in writableFiles {
            let parent = (file.relativePath as NSString).deletingLastPathComponent
            groups[parent, default: []].append(file)
        }
        var canaryDetail: [String: String] = [:]
        var canaryFailedParents: Set<String> = []
        for parent in groups.keys.sorted() {
            let targetDir = parent.isEmpty ? containerPath : (containerPath as NSString).appendingPathComponent(parent)
            let ffiTargetDir = airliftTargetPath(targetDir)
            let canary = airliftCanaryConfirmed(targetDir: ffiTargetDir, pairingPath: pairingPath)
            print("[Deploy] Airlift canary for \(parent.isEmpty ? "(container root)" : parent) -> \(ffiTargetDir): \(canary.confirmed ? "confirmed" : "NOT confirmed") (\(canary.detail))")
            if canary.confirmed { continue }
            canaryFailedParents.insert(parent)
            canaryDetail[parent] = canary.detail
        }
        let canaryFailedFiles = writableFiles.filter { canaryFailedParents.contains(($0.relativePath as NSString).deletingLastPathComponent) }

        // 1b. Clear each existing destination first, when the
        // local grant exists (iOS 26/27). AirTraffic's file
        // move does not replace a file that is already there
        // (device-proven 2026-11-29: expected 33,413 bytes,
        // found 22,656 — the old file still in place), and
        // the FFI has no delete primitive — but the grant
        // held for the backup already reaches the container,
        // so the destination can be removed locally. Only
        // files whose backup succeeded are cleared (a file
        // whose backup failed never reached this step), and
        // only in folders the canary confirmed (a folder the
        // canary did not confirm is never touched). The backup
        // + receipt from section 1 stay in place, so Deploy
        // History can restore the original if the write below
        // then fails. A destination that cannot be cleared is
        // NOT written. Without a grant (iOS 17/18) nothing can
        // be cleared — those files go through the write as
        // before (limit 6).
        var clearError: [String: String] = [:]
        var clearedFiles: Set<String> = []
        if hadGrant {
            for file in writableFiles where existedBefore[file.relativePath] == true {
                let parent = (file.relativePath as NSString).deletingLastPathComponent
                guard !canaryFailedParents.contains(parent) else { continue }
                let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
                guard FileManager.default.fileExists(atPath: destPath) else { continue }
                do {
                    try FileManager.default.removeItem(atPath: destPath)
                    clearedFiles.insert(file.relativePath)
                    print("[Deploy] Airlift cleared existing file \(file.relativePath) before writing")
                } catch {
                    clearError[file.relativePath] = error.localizedDescription
                    print("[Deploy] Airlift could not clear \(file.relativePath): \(error) — this file will not be deployed")
                }
            }
        }
        let writableAfterClear = writableFiles.filter { clearError[$0.relativePath] == nil && !canaryFailedParents.contains(($0.relativePath as NSString).deletingLastPathComponent) }

        // Nothing writable (every file failed its backup, its
        // canary, or is a hidden file): skip the exploit calls
        // — there is nothing to write.
        var rc: Int32 = 0
        var ffiError: String? = nil
        if !writableAfterClear.isEmpty {
            for parent in groups.keys.sorted() {
                guard !canaryFailedParents.contains(parent) else { continue }
                let groupFiles = (groups[parent] ?? []).filter { clearError[$0.relativePath] == nil }
                guard !groupFiles.isEmpty else { continue }
                guard let flatStageDir = stageFlatFilesForAirlift(groupFiles) else {
                    if rc == 0 { rc = 1 }
                    if ffiError == nil { ffiError = "The payloads could not be staged for the Airlift write" }
                    print("[Deploy] Airlift staging failed for folder \(parent.isEmpty ? "(container root)" : parent)")
                    continue
                }
                defer { try? FileManager.default.removeItem(at: flatStageDir) }
                let targetDir = parent.isEmpty ? containerPath : (containerPath as NSString).appendingPathComponent(parent)
                // The FFI gets the normalized /var/... path
                // (fix 7) — the canonical /private/var/...
                // path stays for the local grant, backup and
                // size checks.
                let ffiTargetDir = airliftTargetPath(targetDir)
                var callError: UnsafeMutablePointer<CChar>? = nil
                let callRc = pairingPath.withCString { pairC in
                    flatStageDir.path.withCString { srcC in
                        ffiTargetDir.withCString { tgtC in
                            al_exploit_write_dir(pairC, srcC, tgtC, nil, nil, &callError)
                        }
                    }
                }
                if let p = callError {
                    if ffiError == nil { ffiError = String(validatingUTF8: p) }
                    al_string_free(p)
                }
                print("[Deploy] Airlift write_dir rc=\(callRc) for \(parent.isEmpty ? "(container root)" : parent) (\(groupFiles.count) file(s)) -> \(ffiTargetDir)")
                if rc == 0 { rc = callRc }
            }
        }
        print("[Deploy] Airlift write rc=\(rc) for \(containerPath)\(ffiError.map { " — \($0)" } ?? "")")

        onStage(.verifying)
        // 3. Per-file lines + receipt. A failed exploit call
        // fails every file with its error; a successful one
        // reports verified sizes when a grant exists, and
        // "Sent via Airlift" (unverified) when it does not.
        var lines: [DeployRunLine] = []
        var receiptFiles: [DeployReceiptFile] = []
        var noteKeys: [String] = []
        // Files whose backup failed were never staged and never
        // written — they fail here, honestly.
        for file in package.files where backupError[file.relativePath] != nil {
            lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Backup failed: \(backupError[file.relativePath] ?? "") — not deployed"))
            receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: true, size: file.data.count, status: "failed"))
        }
        // Hidden files were never staged and never written —
        // neither FFI path can carry them (write_dir skips
        // them in Rust). They fail here, honestly, instead
        // of as a size-check mystery.
        for file in unsupportedFiles {
            lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Hidden files cannot be written via Airlift — the exploit skips files whose name starts with '.'"))
            receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: existedBefore[file.relativePath] ?? false, size: file.data.count, status: "failed"))
        }
        // Files whose destination could not be cleared were
        // never staged and never written — the original is
        // still in place, untouched.
        for file in package.files where clearError[file.relativePath] != nil {
            lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Could not clear the existing file before writing: \(clearError[file.relativePath] ?? "") — the original was left untouched"))
            receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: true, size: file.data.count, status: "failed"))
        }
        // Files in a folder the canary did not confirm were
        // never cleared and never written — the originals are
        // still in place, untouched.
        for file in canaryFailedFiles {
            let parent = (file.relativePath as NSString).deletingLastPathComponent
            lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Airlift check failed for \(parent.isEmpty ? "the container root" : parent): \(canaryDetail[parent] ?? "write not confirmed") — nothing was written"))
            receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: existedBefore[file.relativePath] ?? false, size: file.data.count, status: "failed"))
        }
        // If a file was cleared and the write then did not
        // land, the original is copied back from its backup
        // at once (fix 7: fix 6 left the cleared file
        // missing). Returns a note for the result line, or
        // nil when no restore applied.
        func restoreNote(for file: LoadedDeployFile) -> String? {
            guard existedBefore[file.relativePath] == true,
                  clearedFiles.contains(file.relativePath) else { return nil }
            let backupPath = backupDir.appendingPathComponent(file.relativePath).path
            let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
            guard FileManager.default.fileExists(atPath: backupPath) else { return nil }
            do {
                if FileManager.default.fileExists(atPath: destPath) {
                    try FileManager.default.removeItem(atPath: destPath)
                }
                try FileManager.default.copyItem(atPath: backupPath, toPath: destPath)
                print("[Deploy] Airlift restored \(file.relativePath) from backup after the write did not land")
                return "the original was restored from backup"
            } catch {
                print("[Deploy] Airlift could NOT restore \(file.relativePath) from backup: \(error)")
                return "the original could not be restored automatically — restore it from Deploy History"
            }
        }
        if rc != 0 {
            for file in writableAfterClear {
                let note = restoreNote(for: file).map { " — \($0)" } ?? ""
                lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Airlift write failed: \(ffiError ?? "exploit error (rc=\(rc))")\(note)"))
                receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: existedBefore[file.relativePath] ?? false, size: file.data.count, status: "failed"))
            }
        } else {
            if backupUnavailable {
                noteKeys.append("No backup was made — the target container could not be read, so files this deploy replaced cannot be restored from Deploy History.")
            }
            if !hadGrant {
                noteKeys.append("Airlift wrote the files, but they could not be verified on-device — the exploit reported success.")
            }
            for file in writableAfterClear {
                let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
                let existed = existedBefore[file.relativePath] ?? false
                if hadGrant {
                    let size = (try? FileManager.default.attributesOfItem(atPath: destPath))?[.size] as? NSNumber
                    if size?.int64Value == Int64(file.data.count) {
                        lines.append(DeployRunLine(path: file.relativePath, ok: true, message: existed
                            ? "Replaced (\(wtFormatSize(Int64(file.data.count))))"
                            : "Created (\(wtFormatSize(Int64(file.data.count))))"))
                    } else {
                        // Log expected vs actual so the next
                        // device test is diagnostic: an old
                        // file still in place, a truncated
                        // write, and a live app rewriting its
                        // own file all look different here.
                        let found = size?.int64Value
                        print("[Deploy] Airlift size check \(file.relativePath): expected \(file.data.count) bytes, found \(found.map { "\($0) bytes" } ?? "no file")")
                        let note = restoreNote(for: file).map { " — \($0)" } ?? ""
                        lines.append(DeployRunLine(path: file.relativePath, ok: false, message: "Size check failed after writing\(note)"))
                    }
                    receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: existed, size: file.data.count, status: lines.last?.ok == true ? "ok" : "failed"))
                } else {
                    lines.append(DeployRunLine(path: file.relativePath, ok: true, message: "Sent via Airlift"))
                    receiptFiles.append(DeployReceiptFile(path: file.relativePath, existedBefore: false, size: file.data.count, status: "ok"))
                }
                print("[Deploy] Airlift \(file.relativePath): \(lines.last?.ok == true ? "ok" : "FAILED") — \(lines.last?.message ?? "")")
            }
        }

        let receipt = DeployReceipt(
            name: package.name,
            bundleID: package.bundleID,
            scope: package.scope,
            containerPath: containerPath,
            timestamp: ISO8601DateFormatter().string(from: Date()),
            files: receiptFiles,
            backupUnavailable: backupUnavailable,
            method: DeployMethod.airlift.rawValue
        )
        let receiptURL = backupDir.appendingPathComponent("receipt.json")
        if let receiptData = try? JSONEncoder().encode(receipt) {
            try? receiptData.write(to: receiptURL)
            print("[Deploy] Airlift receipt written to \(receiptURL.path)")
        } else {
            print("[Deploy] WARNING: the Airlift receipt could not be written — this deploy will not appear in Deploy History.")
        }

        var result = DeployRunResult(lines: lines, receiptFolderName: folderName)
        result.noteKeys = noteKeys
        return result
    }

    /// Normalize a container path for the Airlift FFI: strip a
    /// leading "/private/var/" to "/var/". This mirrors
    /// aircard's own exploit_find_container
    /// (rust-core/src/exploit.rs, exploit_find_container),
    /// which returns every container as /var/mobile/... — and
    /// every working upstream container write (PosterBoard)
    /// uses that form. Deploy previously passed the raw
    /// canonical path from the local scan
    /// (/private/var/mobile/Containers/...); the write then
    /// reported rc=0 yet nothing landed (device-proven
    /// 2026-11-29, fix 6). Only the string handed to the FFI
    /// is normalized — the local grant, backup, size check and
    /// restore keep using the canonical containerPath.
    ///
    /// Shared with PosterBoardManager (fix round 9) — the
    /// same normalization applies to every FFI target.
    static func airliftTargetPath(_ path: String) -> String {
        if path.hasPrefix("/private/var/") {
            return "/var/" + path.dropFirst("/private/var/".count)
        }
        return path
    }

    /// Run the FFI's own canary (al_exploit_run) against one
    /// target directory: it writes a canary file into the
    /// directory through the AirTraffic symlink and reads it
    /// back through the reverse symlink, returning JSON with
    /// ok / exactBytesRecovered. This is the ONLY verification
    /// the FFI offers — write_dir never reads atc's
    /// post-FileComplete responses, so its rc=0 proves only
    /// that messages were sent. The canary leaves the target
    /// directory clean (the FFI moves the canary file back out
    /// to Media and deletes it itself).
    ///
    /// Shared with PosterBoardManager (fix round 9) — the
    /// same gate applies to every Airlift target folder.
    static func airliftCanaryConfirmed(targetDir: String, pairingPath: String) -> (confirmed: Bool, detail: String) {
        var outJSON: UnsafeMutablePointer<CChar>? = nil
        var outError: UnsafeMutablePointer<CChar>? = nil
        let rc = pairingPath.withCString { pairC in
            targetDir.withCString { tgtC in
                al_exploit_run(pairC, tgtC, nil, nil, &outJSON, &outError)
            }
        }
        defer {
            if let p = outJSON { al_string_free(p) }
            if let p = outError { al_string_free(p) }
        }
        if rc != 0 {
            let err = outError.flatMap { String(validatingUTF8: $0) } ?? "exploit error (rc=\(rc))"
            return (false, err)
        }
        guard let jsonStr = outJSON.flatMap({ String(validatingUTF8: $0) }),
              let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (false, "canary returned unreadable JSON")
        }
        let ok = obj["ok"] as? Bool ?? false
        let exact = obj["exactBytesRecovered"] as? Bool ?? false
        return (ok && exact, "ok=\(ok) exactBytesRecovered=\(exact)")
    }

    /// Stage one parent folder's files FLAT (leaf names
    /// only) into a fresh temp dir, ready for a single
    /// al_exploit_write_dir call whose target is that
    /// folder. Flat is a hard requirement: write_dir only
    /// collects files sitting directly at the top level of
    /// its source dir. Nil when staging fails.
    private static func stageFlatFilesForAirlift(_ files: [LoadedDeployFile]) -> URL? {
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("airlift_deploy_\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
            for file in files {
                let leaf = (file.relativePath as NSString).lastPathComponent
                try file.data.write(to: stageDir.appendingPathComponent(leaf))
            }
            return stageDir
        } catch {
            print("[Deploy] Airlift staging failed: \(error)")
            try? FileManager.default.removeItem(at: stageDir)
            return nil
        }
    }

    private static func performDeploy(package: LoadedDeployPackage, containerPath: String, method: DeployMethod, onStage: @escaping (DeployStage) -> Void = { _ in }) -> DeployRunResult {
        guard let storeRoot = storeRootURL() else {
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "The App Group container is unavailable, so there is no backup store — nothing was deployed.")],
                receiptFolderName: nil
            )
        }
        let folderName = "\(timestampStamp())-\(package.bundleID.replacingOccurrences(of: "/", with: "_"))"
        let backupDir = storeRoot.appendingPathComponent(folderName, isDirectory: true)

        // The execution grant is held across backup, write
        // and verify, and released only when all three are
        // done (WorkFile's BlobSwap grant is a consumed
        // extension with no release — it simply stays alive
        // for the process; Normal's handle is released here).
        let grant = acquireLocalGrant(path: containerPath, method: method)
        guard grant.granted else {
            // Normal: the v8.0 message verbatim, code included.
            // WorkFile: BlobSwap has no code to name.
            let message = method == .normal
                ? "The sandbox extension for the target container was refused (code \(grant.code)) — nothing was deployed."
                : "The \(method.logName) could not grant access to the target container — nothing was deployed. Try switching the deploy method above."
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: message)],
                receiptFolderName: nil
            )
        }
        defer { grant.release() }

        do {
            try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        } catch {
            print("[Deploy] could not create the backup folder \(backupDir.path): \(error)")
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "The backup folder could not be created — nothing was deployed.")],
                receiptFolderName: nil
            )
        }

        // Phased like the staged status the user watches:
        // back up EVERY existing file first, then write,
        // then verify sizes. Per-file outcomes are the same
        // as the old interleaved loop (a file whose folder
        // or backup failed is not written; the rest still
        // deploy) — only the order changed, so no file is
        // replaced before its own backup exists.
        struct PendingFile {
            let file: LoadedDeployFile
            let destPath: String
            let existed: Bool
            var ok: Bool
            var message: String
        }
        onStage(.backingUp)
        var pending: [PendingFile] = []
        for file in package.files {
            let destPath = (containerPath as NSString).appendingPathComponent(file.relativePath)
            let existed = FileManager.default.fileExists(atPath: destPath)
            var ok = true
            var message = ""

            let parent = (destPath as NSString).deletingLastPathComponent
            do {
                try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            } catch {
                ok = false
                message = "Could not create the folder: \(error.localizedDescription)"
            }

            if ok && existed {
                let backupPath = backupDir.appendingPathComponent(file.relativePath).path
                do {
                    try FileManager.default.createDirectory(atPath: (backupPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                    try FileManager.default.copyItem(atPath: destPath, toPath: backupPath)
                    print("[Deploy][\(method.logName)] backed up \(file.relativePath)")
                } catch {
                    ok = false
                    message = "Backup failed: \(error.localizedDescription)"
                }
            }
            pending.append(PendingFile(file: file, destPath: destPath, existed: existed, ok: ok, message: message))
        }

        onStage(.writing)
        for index in pending.indices where pending[index].ok {
            let file = pending[index].file
            if writeDataInPlace(path: pending[index].destPath, data: file.data) {
                pending[index].message = pending[index].existed
                    ? "Replaced (\(wtFormatSize(Int64(file.data.count))))"
                    : "Created (\(wtFormatSize(Int64(file.data.count))))"
            } else {
                pending[index].ok = false
                pending[index].message = "Write failed"
            }
        }

        onStage(.verifying)
        for index in pending.indices where pending[index].ok {
            let size = (try? FileManager.default.attributesOfItem(atPath: pending[index].destPath))?[.size] as? NSNumber
            if size?.int64Value != Int64(pending[index].file.data.count) {
                pending[index].ok = false
                pending[index].message = "Size check failed after writing"
            }
        }

        var lines: [DeployRunLine] = []
        var receiptFiles: [DeployReceiptFile] = []
        for item in pending {
            lines.append(DeployRunLine(path: item.file.relativePath, ok: item.ok, message: item.message))
            receiptFiles.append(DeployReceiptFile(
                path: item.file.relativePath,
                existedBefore: item.existed,
                size: item.file.data.count,
                status: item.ok ? "ok" : "failed"
            ))
            print("[Deploy][\(method.logName)] \(item.file.relativePath): \(item.ok ? "ok" : "FAILED") — \(item.message)")
        }

        let receipt = DeployReceipt(
            name: package.name,
            bundleID: package.bundleID,
            scope: package.scope,
            containerPath: containerPath,
            timestamp: ISO8601DateFormatter().string(from: Date()),
            files: receiptFiles,
            method: method.rawValue
        )
        let receiptURL = backupDir.appendingPathComponent("receipt.json")
        if let receiptData = try? JSONEncoder().encode(receipt) {
            try? receiptData.write(to: receiptURL)
            print("[Deploy][\(method.logName)] receipt written to \(receiptURL.path)")
        } else {
            print("[Deploy][\(method.logName)] WARNING: the receipt could not be written — this deploy will not appear in Deploy History.")
        }

        return DeployRunResult(lines: lines, receiptFolderName: folderName)
    }

    /// Write data to a file: in place (truncate + write +
    /// synchronize) when the file exists, created directly
    /// when it does not.
    static func writeDataInPlace(path: String, data: Data) -> Bool {
        let files = FileManager.default
        if !files.fileExists(atPath: path) {
            return files.createFile(atPath: path, contents: data)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return false }
        do {
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            return true
        } catch {
            try? handle.close()
            return false
        }
    }

    // MARK: History & restore

    static func loadHistory() -> [DeployHistoryEntry] {
        guard let storeRoot = storeRootURL(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: storeRoot.path) else {
            return []
        }
        var entries: [DeployHistoryEntry] = []
        for name in names {
            let folder = storeRoot.appendingPathComponent(name, isDirectory: true)
            let receiptURL = folder.appendingPathComponent("receipt.json")
            guard let data = try? Data(contentsOf: receiptURL),
                  let receipt = try? JSONDecoder().decode(DeployReceipt.self, from: data) else {
                continue
            }
            entries.append(DeployHistoryEntry(folderName: name, folderURL: folder, receipt: receipt))
        }
        // Folder names start with a sortable timestamp, so a
        // descending name sort is newest first.
        return entries.sorted { $0.folderName > $1.folderName }
    }

    /// Restore via `method` — the caller passes the method
    /// recorded on the receipt (old receipts: .normal, the
    /// v8.0 way). WorkFile receipts restore via WorkFile;
    /// Normal/Airlift receipts restore 100% v8.0. No silent
    /// cross-method fallback.
    func restore(entry: DeployHistoryEntry, containers: [AppContainer], method: DeployMethod) {
        guard !isRestoring else { return }
        isRestoring = true
        restoreResult = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performRestore(entry: entry, containers: containers, method: method)
            DispatchQueue.main.async {
                self?.isRestoring = false
                self?.restoreResult = result
                // Container contents changed: the cached App
                // Data scan is stale, so the next App Data
                // visit rescans.
                if result.succeeded > 0 {
                    AppDataManager.shared.invalidateScanCache()
                }
            }
        }
    }

    private static func performRestore(entry: DeployHistoryEntry, containers: [AppContainer], method: DeployMethod) -> DeployRunResult {
        let receipt = entry.receipt
        // Restore follows the method that deployed (the caller
        // passes receipt.method; old receipts pass .normal).
        // WorkFile receipts restore via WorkFile (BlobSwap +
        // metadata scan). Normal/Airlift receipts restore
        // 100% v8.0: recorded path, else scan/pathleak
        // re-resolution, consumeExtension grant. No silent
        // cross-method fallback either way — a failure names
        // the method that failed.
        let isWorkFile = method == .workFile
        print("[Deploy][Restore] restore of \(entry.folderName) started (\(receipt.bundleID), scope \(receipt.scope), deployed via \(receipt.method.isEmpty ? "unknown (old receipt)" : receipt.method), restoring via \(method.logName))")

        // A receipt whose deploy could not back anything up
        // (Airlift on iOS 17/18) holds no originals at all:
        // restoring would have to guess, so it refuses outright
        // instead of deleting files it cannot replace.
        if receipt.backupUnavailable {
            print("[Deploy][Restore] restore refused — receipt \(entry.folderName) has no backup (Airlift could not read the originals)")
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: "No backup was made for this deploy (Airlift on iOS 17/18 cannot read the originals), so nothing can be restored automatically.")],
                receiptFolderName: nil
            )
        }

        // The recorded container path is used while it still
        // exists; otherwise the target is re-resolved by
        // bundle ID, exactly like a fresh deploy of the same
        // method (v8.0 for Normal/Airlift, WorkFile scan for
        // WorkFile).
        var containerPath = receipt.containerPath
        if isWorkFile {
            // Grant the recorded container before asking
            // whether it exists — without a grant the sandbox
            // answers "no" for containers that are really
            // there, which would force a needless re-scan.
            let outcome = WFBlobSwap.grantBlockingDetailed(path: containerPath)
            print("[Deploy][Restore] WorkFile grant for recorded container \(containerPath) -> \(outcome)")
        }
        var isDirectory: ObjCBool = false
        let recordedExists = FileManager.default.fileExists(atPath: containerPath, isDirectory: &isDirectory) && isDirectory.boolValue
        if !recordedExists {
            print("[Deploy] recorded container \(containerPath) no longer exists — re-resolving by bundle ID")
            let resolved: String?
            var workFileFailure: WorkFileScanFailure?
            if isWorkFile {
                // Same detailed scan as a fresh WorkFile
                // deploy, so a restore failure names the
                // step that broke too.
                let scan = findContainerWorkFile(scope: receipt.scope, identifier: receipt.bundleID)
                resolved = scan.path
                workFileFailure = scan.failure
            } else {
                switch receipt.scope {
                case "Application":
                    resolved = containers.first(where: { $0.bundleID == receipt.bundleID })?.path
                case "AppGroup":
                    resolved = findContainerV8(root: "/var/mobile/Containers/Shared/AppGroup", identifier: receipt.bundleID)
                default:
                    resolved = findContainerV8(root: "/var/mobile/Containers/Data/System", identifier: receipt.bundleID)
                }
            }
            guard let resolved else {
                let message: String
                if isWorkFile {
                    switch workFileFailure {
                    case .grantFailed:
                        message = "The WorkFile Method could not grant access to the containers folder (BlobSwap grant refused), so \(receipt.bundleID) could not be looked up. Nothing was restored."
                    case .metadataUnreadable(let listed, let readable):
                        message = "The WorkFile Method listed \(listed) container(s) but could only read the metadata of \(readable), so \(receipt.bundleID) could not be identified. Nothing was restored."
                    case .ambiguousMatch(let count):
                        message = "\(receipt.bundleID) matches \(count) containers (team-suffixed identifiers), so WorkFile refuses to guess which one is the target. Nothing was restored."
                    default:
                        message = "Target container not found for \(receipt.bundleID) — the recorded container is gone and the WorkFile Method scan found nothing. Nothing was restored."
                    }
                } else {
                    message = "Target container not found for \(receipt.bundleID) — the recorded container is gone and re-resolution found nothing. For Application scope, open App Data and let the container scan finish, then restore again."
                }
                return DeployRunResult(
                    lines: [DeployRunLine(path: "", ok: false, message: message)],
                    receiptFolderName: nil
                )
            }
            containerPath = resolved
            print("[Deploy] re-resolved \(receipt.bundleID) -> \(containerPath)")
        }

        let grant = acquireLocalGrant(path: containerPath, method: isWorkFile ? .workFile : .normal)
        guard grant.granted else {
            // Normal/Airlift: the v8.0 message verbatim, code
            // included. WorkFile: BlobSwap has no code.
            let message = isWorkFile
                ? "The WorkFile Method could not grant access to the target container — nothing was restored."
                : "The sandbox extension for the target container was refused (code \(grant.code)) — nothing was restored."
            return DeployRunResult(
                lines: [DeployRunLine(path: "", ok: false, message: message)],
                receiptFolderName: nil
            )
        }
        defer { grant.release() }

        var lines: [DeployRunLine] = []
        for file in receipt.files {
            let destPath = (containerPath as NSString).appendingPathComponent(file.path)
            var ok = true
            var message = ""
            if file.existedBefore {
                let backupPath = entry.folderURL.appendingPathComponent(file.path).path
                if let data = try? Data(contentsOf: URL(fileURLWithPath: backupPath)) {
                    do {
                        try FileManager.default.createDirectory(atPath: (destPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                    } catch {
                        ok = false
                        message = "Could not create the folder: \(error.localizedDescription)"
                    }
                    if ok {
                        if writeDataInPlace(path: destPath, data: data) {
                            message = "Restored (\(wtFormatSize(Int64(data.count))))"
                        } else {
                            ok = false
                            message = "Write failed"
                        }
                    }
                } else {
                    ok = false
                    message = "The backup copy is missing"
                }
            } else {
                // The deploy created this file; restoring
                // removes it again.
                if FileManager.default.fileExists(atPath: destPath) {
                    do {
                        try FileManager.default.removeItem(atPath: destPath)
                        message = "Removed (created by the deploy)"
                    } catch {
                        ok = false
                        message = "Could not remove the file: \(error.localizedDescription)"
                    }
                } else {
                    message = "Already absent (created by the deploy)"
                }
            }
            lines.append(DeployRunLine(path: file.path, ok: ok, message: message))
            print("[Deploy][Restore] \(file.path): \(ok ? "ok" : "FAILED") — \(message)")
        }
        return DeployRunResult(lines: lines, receiptFolderName: nil)
    }
}

// MARK: - Package store & builder support
//
// Packages authored in the app live as folders in the App
// Group container: DeployPackages/<id>/ holding a
// manifest.json plus its payload files — the exact folder
// layout loadPackage(from:) already accepts. Everything in
// this section only ever reads or writes inside those
// package folders. Validation is the loader's own
// (buildPackage): a draft is saved only when the loader
// would accept it, and deploying a stored package goes
// through the same loadPackage -> resolve -> deploy path as
// an externally picked one. Nothing here touches deployed
// files or Deploy History receipts.

struct StoredDeployPackageFile: Identifiable {
    let id = UUID()
    /// File name inside the package folder (the manifest's
    /// "source"); payloads sit next to manifest.json.
    var payloadName: String
    /// Where the file goes inside the target container (the
    /// manifest's "path"); editable in the builder.
    var destinationPath: String
    /// Payload size in bytes, for display.
    var size: Int
}

struct StoredDeployPackage: Identifiable {
    /// The folder name inside DeployPackages/.
    let id: String
    let folderURL: URL
    var name: String?
    var bundleID: String
    /// "Application" | "AppGroup" | "InternalDaemon"
    var scope: String
    var files: [StoredDeployPackageFile]

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return bundleID.isEmpty ? "Untitled package" : bundleID
    }
}

extension DeployManager {

    // MARK: Store location

    /// DeployPackages/ inside our own App Group container.
    /// Nil when the group container does not resolve — the
    /// builder then honestly reports the store as unavailable.
    static func packageStoreRootURL() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroupResolver.resolvedGroup) else {
            print("[Deploy] App Group container unavailable — no package store.")
            return nil
        }
        return groupURL.appendingPathComponent("DeployPackages", isDirectory: true)
    }

    // MARK: Listing

    static func loadStoredPackages() -> [StoredDeployPackage] {
        guard let root = packageStoreRootURL(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else {
            return []
        }
        var packages: [StoredDeployPackage] = []
        for name in names {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  let stored = loadStoredPackage(folderURL: folder) else {
                continue
            }
            packages.append(stored)
        }
        return packages.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    /// Load one stored package folder through the regular
    /// package loader, so a stored package is by construction
    /// one the importer would accept. Nil when the folder
    /// does not hold a valid package (yet — e.g. a new draft
    /// whose manifest has never been saved).
    static func loadStoredPackage(folderURL: URL) -> StoredDeployPackage? {
        switch loadPackage(from: folderURL) {
        case .failure:
            return nil
        case .success(let loaded):
            let files = loaded.files.map {
                StoredDeployPackageFile(
                    payloadName: normalizePackagePath($0.source),
                    destinationPath: $0.relativePath,
                    size: $0.data.count
                )
            }
            return StoredDeployPackage(
                id: folderURL.lastPathComponent,
                folderURL: folderURL,
                name: loaded.name,
                bundleID: loaded.bundleID,
                scope: loaded.scope,
                files: files
            )
        }
    }

    // MARK: Drafts & payloads

    /// Create the folder for a brand-new package and return
    /// its empty draft. Payloads are copied in as they are
    /// added in the builder; the manifest is written on the
    /// first save.
    static func makeNewStoredPackage() -> StoredDeployPackage? {
        guard let root = packageStoreRootURL() else { return nil }
        let id = UUID().uuidString
        let folder = root.appendingPathComponent(id, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            print("[Deploy] could not create the package folder \(folder.path): \(error)")
            return nil
        }
        print("[Deploy] new package draft created: \(id)")
        return StoredDeployPackage(
            id: id, folderURL: folder,
            name: nil, bundleID: "", scope: "Application", files: []
        )
    }

    /// Copy a picked file into a package folder under a
    /// unique flat name (name, name-2, name-3, … before the
    /// extension). Returns the payload name and size, or nil
    /// when the copy fails.
    static func addPayload(to folderURL: URL, from sourceURL: URL, takenNames: Set<String>) -> (name: String, size: Int)? {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: sourceURL) else {
            print("[Deploy] payload pick could not be read: \(sourceURL.path)")
            return nil
        }
        let candidate = uniquePayloadName(for: sourceURL.lastPathComponent, takenNames: takenNames, folderURL: folderURL)
        let destination = folderURL.appendingPathComponent(candidate)
        do {
            try data.write(to: destination)
        } catch {
            print("[Deploy] payload copy failed for \(candidate): \(error)")
            return nil
        }
        print("[Deploy] payload added to package \(folderURL.lastPathComponent): \(candidate) (\(data.count) bytes)")
        return (candidate, data.count)
    }

    /// Add the contents of a picked .zip as payloads: every
    /// entry becomes one payload file, stored flat under a
    /// unique name, with its destination defaulting to the
    /// entry's own path inside the archive — the zip knows
    /// where its files go. manifest.json, __MACOSX noise
    /// and .DS_Store entries are skipped: a builder zip is
    /// imported whole through Import Package, not added
    /// file by file. Returns the added rows, or an error
    /// when the archive cannot be read or holds nothing
    /// usable. Files already written are removed again on
    /// failure, so a failed add leaves nothing behind.
    static func addZipPayloads(to folderURL: URL, from sourceURL: URL, takenNames: Set<String>) -> Result<[(name: String, destination: String, size: Int)], DeployError> {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: sourceURL) else {
            return .failure(DeployError(message: "The picked ZIP file could not be read."))
        }
        let entries: [String: Data]
        switch zipEntries(from: data) {
        case .failure(let error): return .failure(error)
        case .success(let dict): entries = dict
        }
        var rows: [(name: String, destination: String, size: Int)] = []
        var written: [URL] = []
        var taken = takenNames
        for (entryPath, entryData) in entries.sorted(by: { $0.key < $1.key }) {
            if entryPath == "manifest.json" { continue }
            if entryPath.hasPrefix("__MACOSX/") { continue }
            if (entryPath as NSString).lastPathComponent == ".DS_Store" { continue }
            guard let destination = cleanRelativePath(entryPath) else { continue }
            let payloadName = uniquePayloadName(for: (entryPath as NSString).lastPathComponent, takenNames: taken, folderURL: folderURL)
            taken.insert(payloadName)
            let destURL = folderURL.appendingPathComponent(payloadName)
            do {
                try entryData.write(to: destURL)
            } catch {
                for url in written { try? FileManager.default.removeItem(at: url) }
                return .failure(DeployError(message: "A file from the ZIP could not be copied into the package: \(error.localizedDescription)"))
            }
            written.append(destURL)
            rows.append((payloadName, destination, entryData.count))
            print("[Deploy] ZIP payload added: \(entryPath) -> \(payloadName) (dest \(destination))")
        }
        guard !rows.isEmpty else {
            return .failure(DeployError(message: "The ZIP holds no files that can be added as payloads."))
        }
        return .success(rows)
    }

    /// Remove a payload file from a package folder (used
    /// when its entry is removed in the builder). Only ever
    /// touches the package's own folder.
    static func removePayload(from folderURL: URL, payloadName: String) {
        let url = folderURL.appendingPathComponent(payloadName)
        do {
            try FileManager.default.removeItem(at: url)
            print("[Deploy] payload removed from package \(folderURL.lastPathComponent): \(payloadName)")
        } catch {
            print("[Deploy] payload remove failed for \(payloadName): \(error)")
        }
    }

    /// A payload name that collides with nothing: not with
    /// the names already used by the draft and not with a
    /// file already sitting in the package folder.
    private static func uniquePayloadName(for original: String, takenNames: Set<String>, folderURL: URL?) -> String {
        let ns = original as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var candidate = original
        var counter = 2
        while takenNames.contains(candidate)
                || (folderURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(candidate).path) } ?? false) {
            candidate = ext.isEmpty ? "\(base)-\(counter)" : "\(base)-\(counter).\(ext)"
            counter += 1
        }
        return candidate
    }

    // MARK: Saving

    /// Validate the draft exactly like the loader validates
    /// an imported package and, only when it passes, write
    /// manifest.json into the package folder. A rejected
    /// draft leaves the manifest on disk untouched; nothing
    /// outside the package folder is ever written. The
    /// returned package is reloaded from disk, so the
    /// builder afterwards shows the canonical stored form.
    static func saveStoredPackage(_ package: StoredDeployPackage) -> Result<StoredDeployPackage, DeployError> {
        do {
            try FileManager.default.createDirectory(at: package.folderURL, withIntermediateDirectories: true)
        } catch {
            return .failure(DeployError(message: "The package folder could not be created: \(error.localizedDescription)"))
        }

        var manifest: [String: Any] = [
            "bundleID": package.bundleID.trimmingCharacters(in: .whitespacesAndNewlines),
            "scope": package.scope,
            "files": package.files.map { ["path": $0.destinationPath, "source": $0.payloadName] },
        ]
        if let name = package.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            manifest["name"] = name
        }
        guard let manifestData = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) else {
            return .failure(DeployError(message: "The manifest could not be encoded."))
        }

        var entries: [String: Data] = ["manifest.json": manifestData]
        for file in package.files {
            let payloadURL = package.folderURL.appendingPathComponent(file.payloadName)
            guard let data = try? Data(contentsOf: payloadURL) else {
                return .failure(DeployError(message: "The payload file \"\(file.payloadName)\" could not be read from the package folder."))
            }
            entries[normalizePackagePath(file.payloadName)] = data
        }

        // The loader's own validation is the gate.
        switch buildPackage(entries: entries) {
        case .failure(let error):
            print("[Deploy] package save rejected: \(error.message)")
            return .failure(error)
        case .success:
            break
        }

        do {
            try manifestData.write(to: package.folderURL.appendingPathComponent("manifest.json"))
        } catch {
            return .failure(DeployError(message: "The manifest could not be written: \(error.localizedDescription)"))
        }
        print("[Deploy] package saved: \(package.displayName) — \(package.bundleID), scope \(package.scope), \(package.files.count) file(s)")
        guard let stored = loadStoredPackage(folderURL: package.folderURL) else {
            return .failure(DeployError(message: "The package was written but could not be reloaded."))
        }
        return .success(stored)
    }

    // MARK: Import & delete

    /// Copy an externally picked package into the store and
    /// return it ready for the builder. The package is
    /// loaded and validated by the regular loader first;
    /// payloads are flattened to sit flat next to the new
    /// manifest.json. A failed import leaves no folder
    /// behind.
    static func importIntoStore(from url: URL) -> Result<StoredDeployPackage, DeployError> {
        let loaded: LoadedDeployPackage
        switch loadPackage(from: url) {
        case .failure(let error):
            return .failure(error)
        case .success(let package):
            loaded = package
        }
        guard let draft = makeNewStoredPackage() else {
            return .failure(DeployError(message: "The package store is unavailable (the App Group container did not resolve)."))
        }
        var taken = Set<String>()
        var files: [StoredDeployPackageFile] = []
        for file in loaded.files {
            let original = (normalizePackagePath(file.source) as NSString).lastPathComponent
            let candidate = uniquePayloadName(for: original, takenNames: taken, folderURL: nil)
            taken.insert(candidate)
            do {
                try file.data.write(to: draft.folderURL.appendingPathComponent(candidate))
            } catch {
                deleteStoredPackage(draft)
                return .failure(DeployError(message: "A payload file could not be copied into the store: \(error.localizedDescription)"))
            }
            files.append(StoredDeployPackageFile(payloadName: candidate, destinationPath: file.relativePath, size: file.data.count))
        }
        var stored = draft
        stored.name = loaded.name
        stored.bundleID = loaded.bundleID
        stored.scope = loaded.scope
        stored.files = files
        switch saveStoredPackage(stored) {
        case .failure(let error):
            deleteStoredPackage(draft)
            return .failure(error)
        case .success(let saved):
            print("[Deploy] package imported into the store: \(saved.displayName) (\(saved.id))")
            return .success(saved)
        }
    }

    /// Delete a stored package folder. Only folders directly
    /// inside DeployPackages/ can be removed; files the
    /// package already deployed and Deploy History receipts
    /// live elsewhere and are not touched.
    @discardableResult
    static func deleteStoredPackage(_ package: StoredDeployPackage) -> Bool {
        guard let root = packageStoreRootURL() else { return false }
        let folder = package.folderURL.standardizedFileURL
        guard folder.deletingLastPathComponent().path == root.standardizedFileURL.path else {
            print("[Deploy] delete refused — \(folder.path) is not inside the package store")
            return false
        }
        do {
            try FileManager.default.removeItem(at: folder)
            print("[Deploy] package deleted: \(package.displayName) (\(package.id))")
            return true
        } catch {
            print("[Deploy] package delete failed for \(folder.path): \(error)")
            return false
        }
    }

    // MARK: Export

    /// Zip a stored package (manifest.json plus exactly the
    /// payloads its manifest names) into ONE .zip file in
    /// the temporary directory and return its URL for
    /// sharing — the v5 artifact the user saves (in Files)
    /// and Deploy imports. Entries are stored, not
    /// compressed — the subset the app's own ZIP reader
    /// accepts.
    static func exportZipURL(for package: StoredDeployPackage) -> URL? {
        var entries: [(name: String, data: Data)] = []
        let manifestURL = package.folderURL.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL) else {
            print("[Deploy] export refused — \(package.folderURL.path) has no readable manifest.json")
            return nil
        }
        entries.append(("manifest.json", manifestData))
        for file in package.files {
            let payloadURL = package.folderURL.appendingPathComponent(file.payloadName)
            guard let data = try? Data(contentsOf: payloadURL) else {
                print("[Deploy] export refused — payload \(file.payloadName) could not be read")
                return nil
            }
            entries.append((file.payloadName, data))
        }

        let base = String(package.displayName.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == " " || scalar == "-" || scalar == "_" || scalar == "." {
                return Character(scalar)
            }
            return "-"
        }).trimmingCharacters(in: .whitespaces)
        let fileName = (base.isEmpty ? "DeployPackage" : base) + ".zip"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try makeStoredZip(entries: entries).write(to: url)
        } catch {
            print("[Deploy] export write failed: \(error)")
            return nil
        }
        print("[Deploy] package exported: \(url.path) (\(entries.count) entries)")
        return url
    }

    // MARK: Minimal ZIP writer (stored entries)

    /// Build a ZIP archive with stored (uncompressed)
    /// entries, UTF-8 names — all the bundled reader and
    /// standard tools need.
    static func makeStoredZip(entries: [(name: String, data: Data)]) -> Data {
        func le16(_ value: UInt16) -> Data {
            var v = value.littleEndian
            return Data(bytes: &v, count: 2)
        }
        func le32(_ value: UInt32) -> Data {
            var v = value.littleEndian
            return Data(bytes: &v, count: 4)
        }
        let components = Calendar(identifier: .gregorian).dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: Date()
        )
        let dosTime = UInt16(((components.hour ?? 0) << 11) | ((components.minute ?? 0) << 5) | ((components.second ?? 0) / 2))
        let dosDate = UInt16((((components.year ?? 1980) - 1980) << 9) | ((components.month ?? 1) << 5) | (components.day ?? 1))

        var out = Data()
        var central = Data()
        for entry in entries {
            let nameBytes = [UInt8](entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(out.count)

            out += le32(0x0403_4B50)              // local file header
            out += le16(20)                       // version needed
            out += le16(0x0800)                   // flag: UTF-8 names
            out += le16(0)                        // method: stored
            out += le16(dosTime)
            out += le16(dosDate)
            out += le32(crc)
            out += le32(size)                     // compressed size
            out += le32(size)                     // uncompressed size
            out += le16(UInt16(nameBytes.count))
            out += le16(0)                        // extra length
            out += Data(nameBytes)
            out += entry.data

            central += le32(0x0201_4B50)          // central directory
            central += le16(20)                   // version made by
            central += le16(20)                   // version needed
            central += le16(0x0800)
            central += le16(0)
            central += le16(dosTime)
            central += le16(dosDate)
            central += le32(crc)
            central += le32(size)
            central += le32(size)
            central += le16(UInt16(nameBytes.count))
            central += le16(0)                    // extra length
            central += le16(0)                    // comment length
            central += le16(0)                    // disk number
            central += le16(0)                    // internal attributes
            central += le32(0)                    // external attributes
            central += le32(localOffset)
            central += Data(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out += central
        out += le32(0x0605_4B50)                  // end of central directory
        out += le16(0)                            // disk number
        out += le16(0)                            // CD start disk
        out += le16(UInt16(entries.count))        // entries on this disk
        out += le16(UInt16(entries.count))        // total entries
        out += le32(UInt32(central.count))
        out += le32(cdOffset)
        out += le16(0)                            // comment length
        return out
    }

    /// CRC-32 (the ZIP polynomial), for the stored entries
    /// written by makeStoredZip. The table is rebuilt per
    /// call — exports are small and infrequent.
    private static func crc32(_ data: Data) -> UInt32 {
        let table: [UInt32] = (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = (crc >> 8) ^ table[Int((crc ^ UInt32(byte)) & 0xFF)]
        }
        return crc ^ 0xFFFF_FFFF
    }
}
