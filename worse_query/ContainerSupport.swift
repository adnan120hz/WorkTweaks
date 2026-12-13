import Foundation
import Darwin

// MARK: - Container support (Gestalt-Tweak fork primitives)
//
// Everything in this file is the Gestalt-Tweak fork's own
// machinery, the same code the worse_query PoC ships:
//
//  - Grants go through `consumeExtension` / `releaseExtension`
//    (SandboxBridge.swift), the direct port of the fork's
//    ContentView.consumeExtension: worse_query(path, group,
//    alt_flags, create_dir) with alt_flags = true ONLY for
//    AppGroup paths on iOS 26 and create_dir = false — the only
//    argument pattern the fork ever uses.
//  - Container enumeration is the fork's pathleak (pathleak.m):
//    a fresh temp file's inode is the scan cap, and fsgetpath
//    brute-forces inodes 1...cap, returning the filter path's
//    direct children. The fork's ContentView calls this its
//    "reliable, but insanely slow" method; for container roots
//    it is the ONLY method the fork offers on iOS 27 (its
//    parentdir grant works, in the fork's own words, "only on
//    directories that can get a parent directory extension
//    (AppGroup and System on 27.x)" — a grant on
//    /var/mobile/Containers/Data/Application is refused by the
//    kernel with -6, so this file never attempts one).
//  - A container's identifier is read the fork's way
//    (ContentView.leakPaths): consume an extension on the
//    container directory itself, then getxattr(
//    "com.apple.containermanager.identifier"), then release.

/// Fork leakPaths enumeration: the direct children of `root`
/// found by pathleak, or nil when the baseline inode could not
/// be established. Slow by design (one fsgetpath per inode up
/// to the baseline) — call off the main thread. Logs the method,
/// the cap, the elapsed time, and the hit count so a device
/// test explains itself. The root is canonicalized with
/// canonicalScanPath before scanning: pathleak's literal
/// prefix match needs the canonical /private spelling that
/// fsgetpath returns (a /var/... root can never match), and
/// the children come back in that same /private form.
func wtPathleakChildren(_ root: String) -> [String]? {
    let files = FileManager.default
    let baselineURL = files.temporaryDirectory.appendingPathComponent(".baseline_\(UUID().uuidString)")
    var baselineInode: UInt64 = 0
    do {
        try "helloworld".write(to: baselineURL, atomically: true, encoding: .utf8)
        var baselineInfo = stat()
        if stat(baselineURL.path, &baselineInfo) == 0 {
            baselineInode = baselineInfo.st_ino
            print("(containers) baseline: \(baselineInode)")
        }
        try files.removeItem(at: baselineURL)
    } catch {
        print("(containers) failed to get baseline inode: \(error)")
    }
    guard baselineInode > 0 else { return nil }

    let scanRoot = canonicalScanPath(root)
    if scanRoot != root {
        print("(containers) canonicalized scan root: \(root) -> \(scanRoot)")
    }

    print("(containers) pathleak scan of \(scanRoot) up to inode \(baselineInode) — this can take a while…")
    let started = Date()
    let found = pathleak(scanRoot, baselineInode) ?? []
    let elapsed = Date().timeIntervalSince(started)
    print(String(format: "(containers) pathleak found %d container(s) under %@ in %.1fs.", found.count, scanRoot, elapsed))
    return found.sorted()
}

/// Fork identifier read: grant the container directory itself
/// (consumeExtension, the fork's argument pattern), read the
/// "com.apple.containermanager.identifier" xattr, release.
/// Returns nil when the grant is refused or the xattr is absent.
///
/// Fallback (2026-12-12, App Data / Deploy report): when the
/// xattr comes back empty, read the container's metadata plist
/// under the SAME grant — key MCMMetadataIdentifier — the exact
/// pattern PosterBoardManager.metadataIdentifier already uses.
/// On iOS 17/18/26.0–27.3 beta 1 (except 27.0.1, where the
/// xattr works) the xattr read fails for every container even
/// though the grant itself works — the scan proves it: item
/// counts read fine under the grant, but every row is a bare
/// UUID, so Deploy can never match its target bundle ID and
/// falls into a minutes-long re-enumeration that fails the
/// same way ("stuck di pencarian container"). File reads under
/// the grant work on those versions, so the plist resolves
/// what the xattr cannot. xattr stays first, so 27.0.1
/// behaviour is unchanged; the plist is only tried when the
/// xattr is nil, and a success is logged so a device test can
/// prove which path resolved each container.
///
/// Diagnostics (2026-12-12, iOS 27.3 beta 1 report): every
/// failure step now logs why — grant handle code, xattr errno,
/// metadata-plist read/parse error — because rows still came
/// back as bare UUIDs there and a silent nil left the Log with
/// nothing to prove which step breaks. Two robustness steps
/// follow the known plist names, still under the same grant:
/// list the container directory and try any other entry whose
/// name contains "metadata" and ends ".plist" (in case the
/// file was renamed on that version), and — for a known-name
/// file that exists in the listing but would not read under
/// the directory grant — one direct grant on the file itself.
/// Logging stays per-container and never includes file
/// contents; on 27.0.1 the xattr succeeds first and none of
/// this runs, so behaviour there is unchanged.
///
/// The 27.3 beta 1 Log then proved both paths dead there
/// (xattr ENOATTR, metadata plist unreadable even under a
/// direct file grant), so call sites now resolve through
/// wtApplicationContainerMap() first and this function is
/// the fallback; its own last resort is the sole
/// <bundleID>.plist in the container's Library/Preferences.
func wtContainerIdentifier(atPath path: String) -> String? {
    let handle = consumeExtension(path)
    guard handle > 0 else {
        print("[containers] \(path) identifier grant failed: handle \(handle)")
        return nil
    }
    defer { releaseExtension(handle) }

    var buf = [CChar](repeating: 0, count: 512)
    let len = getxattr(path, "com.apple.containermanager.identifier", &buf, 511, 0, 0)
    // Capture errno before anything else can overwrite it.
    let xattrErrno = errno
    if len > 0 { return String(cString: buf) }
    print("[containers] \(path) identifier xattr failed: len \(len) errno \(xattrErrno)")

    /// Read + parse one metadata plist, returning the
    /// identifier or a short error description for the Log.
    func identifier(inPlistNamed name: String) -> (identifier: String?, error: String?) {
        let filePath = (path as NSString).appendingPathComponent(name)
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: filePath))
        } catch {
            let nsError = error as NSError
            return (nil, "read \(nsError.domain) \(nsError.code)")
        }
        do {
            let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            guard let dict = plist as? [String: Any],
                  let identifier = dict["MCMMetadataIdentifier"] as? String else {
                return (nil, "no MCMMetadataIdentifier key")
            }
            return (identifier, nil)
        } catch {
            let nsError = error as NSError
            return (nil, "parse \(nsError.domain) \(nsError.code)")
        }
    }

    let knownNames = [".com.apple.mobile_container_manager.metadata.plist",
                      "com.apple.mobile_container_manager.metadata.plist"]
    for name in knownNames {
        let result = identifier(inPlistNamed: name)
        if let identifier = result.identifier {
            print("[containers] \(path) identifier via metadata plist \(name): \(identifier)")
            return identifier
        }
        print("[containers] \(path) metadata plist \(name) failed: \(result.error ?? "unknown")")
    }

    // Both known names failed. List the container under the
    // same grant: the listing proves whether a known-name file
    // exists at all, and surfaces a renamed metadata plist.
    var entries: [String] = []
    do {
        entries = try FileManager.default.contentsOfDirectory(atPath: path)
    } catch {
        let nsError = error as NSError
        print("[containers] \(path) listing failed under grant: \(nsError.domain) \(nsError.code)")
        // Fall through to the Preferences fallback below
        // instead of giving up here.
    }

    // A known-name file exists but would not read under the
    // directory grant: try one direct grant on the file path.
    if let existingName = knownNames.first(where: { entries.contains($0) }) {
        let filePath = (path as NSString).appendingPathComponent(existingName)
        let fileHandle = consumeExtension(filePath)
        if fileHandle > 0 {
            let result = identifier(inPlistNamed: existingName)
            releaseExtension(fileHandle)
            if let identifier = result.identifier {
                print("[containers] \(path) identifier via direct file grant on \(existingName): \(identifier)")
                return identifier
            }
            print("[containers] \(path) direct file grant on \(existingName) still failed: \(result.error ?? "unknown")")
        } else {
            print("[containers] \(path) direct file grant on \(existingName) failed: handle \(fileHandle)")
        }
    }

    // Any other metadata-looking plist in the listing.
    for name in entries where !knownNames.contains(name)
        && name.lowercased().contains("metadata")
        && name.lowercased().hasSuffix(".plist") {
        let result = identifier(inPlistNamed: name)
        if let identifier = result.identifier {
            print("[containers] \(path) identifier via metadata plist \(name): \(identifier)")
            return identifier
        }
        print("[containers] \(path) metadata plist \(name) failed: \(result.error ?? "unknown")")
    }

    // Last resort: the container's own Preferences folder.
    // Most apps keep a <bundleID>.plist there; system and
    // app-group plists (com.apple.*, group.*) are not the
    // app's own ID and are excluded. Exactly one candidate
    // resolves; zero or several return nil — never guess
    // between candidates, because Deploy writes into the
    // resolved container and the wrong app is worse than an
    // unresolved row. Still under the same grant (directory
    // listings work on 27.3 beta 1 even though file reads
    // of the metadata plist do not).
    let preferencesPath = (path as NSString).appendingPathComponent("Library/Preferences")
    do {
        let preferenceNames = try FileManager.default.contentsOfDirectory(atPath: preferencesPath)
        let candidates = preferenceNames.compactMap { name -> String? in
            guard name.hasSuffix(".plist"), !name.hasPrefix(".") else { return nil }
            let base = String(name.dropLast(".plist".count))
            guard base.contains("."),
                  !base.hasPrefix("com.apple."),
                  !base.hasPrefix("group.") else { return nil }
            return base
        }
        if candidates.count == 1, let only = candidates.first {
            print("[containers] \(path) identifier via sole Preferences plist: \(only)")
            return only
        }
        print("[containers] \(path) Preferences fallback: \(candidates.count) candidate(s), not resolving")
    } catch {
        let nsError = error as NSError
        print("[containers] \(path) Preferences listing failed under grant: \(nsError.domain) \(nsError.code)")
    }
    return nil
}

/// The LSApplicationProxy list behind both maps below, or
/// nil (with a Log line) when LaunchServices cannot be
/// reached dynamically on this iOS.
private func wtApplicationProxies() -> [NSObject]? {
    guard let workspaceClass = NSClassFromString("LSApplicationWorkspace") else {
        print("[containers] LSApplicationWorkspace class unavailable — no app container map")
        return nil
    }
    let classObject = workspaceClass as AnyObject
    guard classObject.responds(to: Selector("defaultWorkspace")),
          let workspace = classObject.perform(Selector("defaultWorkspace"))?.takeUnretainedValue() as? NSObject,
          workspace.responds(to: Selector("allApplications")),
          let proxies = workspace.perform(Selector("allApplications"))?.takeUnretainedValue() as? [NSObject] else {
        print("[containers] LSApplicationWorkspace defaultWorkspace/allApplications unavailable — no app container map")
        return nil
    }
    return proxies
}

/// Exact container identification via LSApplicationWorkspace:
/// canonical data-container path -> bundle ID for every app
/// LaunchServices knows. Dynamic ObjC runtime lookup only —
/// no private framework linking, public SDK only.
///
/// Why this exists (device Log, iOS 27.3 beta 1, 2026-12-12):
/// both fork identifier paths are dead there — the
/// containermanager xattr is absent (getxattr len -1,
/// errno 93 ENOATTR) and the metadata plist exists but will
/// not read even under a direct grant on the file itself
/// (NSCocoaErrorDomain 257), while grants and directory
/// listings work fine. All 288 scanned containers came back
/// as bare UUIDs and Deploy could not find its target.
/// LSApplicationWorkspace needs no grant at all: each
/// LSApplicationProxy carries bundleIdentifier and
/// dataContainerURL, which is exactly the mapping the scan
/// needs. Keys are canonicalized with canonicalScanPath so
/// they match pathleak's /private spelling.
///
/// Every step is guarded (class lookup, responds(to:) before
/// each perform / value(forKey:)) and any failure returns
/// [:] with a Log line — callers fall back to
/// wtContainerIdentifier, so a version where this breaks
/// degrades to the old behaviour instead of crashing.
/// perform returns Unmanaged; takeUnretainedValue is correct
/// here because defaultWorkspace / allApplications follow
/// the standard Cocoa ownership convention (not +1).
func wtApplicationContainerMap() -> [String: String] {
    guard let proxies = wtApplicationProxies() else { return [:] }

    var map: [String: String] = [:]
    var withContainer = 0
    for proxy in proxies {
        guard proxy.responds(to: Selector("bundleIdentifier")),
              proxy.responds(to: Selector("dataContainerURL")),
              let bundleID = proxy.value(forKey: "bundleIdentifier") as? String,
              let containerPath = (proxy.value(forKey: "dataContainerURL") as? NSURL)?.path,
              !bundleID.isEmpty, !containerPath.isEmpty else {
            continue
        }
        withContainer += 1
        map[canonicalScanPath(containerPath)] = bundleID
    }
    print("[containers] LSApplicationWorkspace: \(proxies.count) app(s), \(withContainer) with a data container, \(map.count) mapped")
    return map
}

/// App Group identification via the same official app
/// list: group identifier -> canonical AppGroup container
/// path, from each proxy's groupContainerURLs. Several
/// apps share one group container, so repeats of the same
/// path are expected and deduped; a group identifier that
/// maps to two DIFFERENT paths is dropped and logged
/// instead of guessed — Deploy writes into the resolved
/// container, and the wrong one is worse than a miss.
/// Guarded exactly like wtApplicationContainerMap; any
/// failure returns [:] and callers fall back to the
/// metadata-plist scan.
func wtAppGroupContainerMap() -> [String: String] {
    guard let proxies = wtApplicationProxies() else { return [:] }

    var map: [String: String] = [:]
    var conflicting = Set<String>()
    for proxy in proxies {
        guard proxy.responds(to: Selector("groupContainerURLs")),
              let groups = proxy.value(forKey: "groupContainerURLs") as? NSDictionary else {
            continue
        }
        for key in groups.allKeys {
            guard let groupID = key as? String, !groupID.isEmpty,
                  let containerPath = (groups.object(forKey: key) as? NSURL)?.path,
                  !containerPath.isEmpty else {
                continue
            }
            let canonical = canonicalScanPath(containerPath)
            if let existing = map[groupID], existing != canonical {
                conflicting.insert(groupID)
                print("[containers] app group \(groupID) maps to two containers (\(existing), \(canonical)) — dropping it, not guessing")
                map[groupID] = nil
            } else if !conflicting.contains(groupID) {
                map[groupID] = canonical
            }
        }
    }
    print("[containers] LSApplicationWorkspace app groups: \(map.count) group container(s) mapped")
    return map
}

/// Bundle ID for one scanned container path from an
/// appMap (canonical path -> bundle ID). Exact canonical
/// match first; when the spellings still differ (a /var
/// vs /private/var form canonicalScanPath did not unify,
/// a trailing slash), join on the container directory
/// name instead: the UUID folder name is the same
/// container in both lists, so matching it against the
/// official list is identification by bundle ID, never a
/// guess from the UUID itself. Only a UNIQUE directory
/// name resolves; several different bundle IDs under one
/// name return nil.
func wtBundleID(forContainerPath path: String, in appMap: [String: String]) -> String? {
    if let exact = appMap[canonicalScanPath(path)] {
        return exact
    }
    let directoryName = (path as NSString).lastPathComponent
    guard !directoryName.isEmpty else { return nil }
    var matches = Set<String>()
    for (containerPath, bundleID) in appMap
    where (containerPath as NSString).lastPathComponent == directoryName {
        matches.insert(bundleID)
    }
    return matches.count == 1 ? matches.first : nil
}

/// Result of one official-app-list lookup: the resolved
/// container path (nil on a miss) plus a short stage
/// description for the Log, so a device test shows
/// exactly which stage identified — or failed to
/// identify — the target.
struct WTContainerLookup {
    var path: String?
    var stage: String
}

/// Identify a target container by bundle ID (Application
/// scope) or group identifier (AppGroup scope) from the
/// official app list — the same LSApplicationWorkspace
/// identification the Normal App Data scan uses (fix
/// 786be4b4), now shared by every Deploy method.
///
/// This is the stage WorkFile was missing: it listed the
/// UUID folders under the containers root and tried to
/// name each one from its metadata plist, but on iOS
/// 27.3 beta 1 that plist will not read under any grant
/// (see wtApplicationContainerMap), so every folder
/// stayed a bare UUID and the target was never found.
/// The app list needs no grant and no plist read: each
/// app already carries its bundle ID and its container
/// path, so the lookup is bundle ID -> path directly.
///
/// Order: exact match in the scope's own family first,
/// then exact in the other family (the cross-family
/// fallback the WorkFile root scan always had, so a
/// package whose scope and identifier disagree about the
/// family still finds its named target), then the ONE
/// team-suffixed bundle ID (identifier + "." + team, this
/// app's own container). Several team-suffixed matches
/// refuse to guess. A miss returns nil with the stage
/// that missed; callers then run their existing
/// metadata-plist / xattr scan as the fallback, so
/// containers the app list does not know (daemons,
/// unlisted groups) keep their old path. The returned
/// path is canonicalized (/private spelling), the form
/// the WorkFile BlobSwap grant requires.
func wtResolveContainerByIdentifier(identifier: String, scope: String) -> WTContainerLookup {
    let appMap = wtApplicationContainerMap()
    // Invert path -> bundle ID. One bundle ID naming two
    // different containers is ambiguous: drop it and log,
    // never pick one.
    var byBundleID: [String: String] = [:]
    var conflicting = Set<String>()
    for (containerPath, bundleID) in appMap {
        if let existing = byBundleID[bundleID], existing != containerPath {
            conflicting.insert(bundleID)
            print("[containers] bundle ID \(bundleID) maps to two containers (\(existing), \(containerPath)) — dropping it, not guessing")
            byBundleID[bundleID] = nil
        } else if !conflicting.contains(bundleID) {
            byBundleID[bundleID] = containerPath
        }
    }
    let byGroupID = wtAppGroupContainerMap()

    if appMap.isEmpty && byGroupID.isEmpty {
        return WTContainerLookup(path: nil, stage: "official app list unavailable (no apps or groups mapped)")
    }

    let families: [(name: String, map: [String: String])] = scope == "AppGroup"
        ? [(name: "AppGroup", map: byGroupID), (name: "Application", map: byBundleID)]
        : [(name: "Application", map: byBundleID), (name: "AppGroup", map: byGroupID)]
    for family in families {
        if let path = family.map[identifier] {
            return WTContainerLookup(
                path: canonicalScanPath(path),
                stage: "official app list, exact \(family.name) match \(identifier) -> \(canonicalScanPath(path))"
            )
        }
    }

    let prefixed = byBundleID.filter { $0.key.hasPrefix(identifier + ".") }
    if prefixed.count == 1, let match = prefixed.first {
        return WTContainerLookup(
            path: canonicalScanPath(match.value),
            stage: "official app list, team-suffixed match \(match.key) -> \(canonicalScanPath(match.value))"
        )
    }
    if prefixed.count > 1 {
        return WTContainerLookup(
            path: nil,
            stage: "official app list, \(prefixed.count) team-suffixed matches for \(identifier) — refusing to guess"
        )
    }
    return WTContainerLookup(
        path: nil,
        stage: "official app list, no match for \(identifier) (\(byBundleID.count) app(s), \(byGroupID.count) group(s) mapped)"
    )
}


/// One container as the worse_query (wq files) scan knows
/// it: path + identifier read the fork's way.
struct WTScannedContainer {
    let path: String
    let identifier: String?
}

/// The worse_query container scan, exactly as App Data
/// Normal runs it: wtPathleakChildren enumerates the root's
/// UUID folders (fsgetpath inode sweep — no grant on the
/// root, which the kernel refuses with -6), then each
/// container is identified by wtBundleID from the official
/// app list when that list answers, else
/// wtContainerIdentifier (consumeExtension grant on the
/// container itself + com.apple.containermanager.identifier
/// xattr, metadata plist / Preferences plist fallbacks).
///
/// Why WorkFile uses this now (device Log 2026-12-13,
/// iOS 27.0.1, build 1fbe3fe1): LSApplicationWorkspace
/// returned 0 apps / 0 mapped on that device and the
/// BlobSwap grant on the containers root was refused
/// (bootstrap resolve NSPOSIXErrorDomain 1), so WorkFile
/// identification failed before it started — while this
/// same scan enumerated and identified containers in App
/// Data on the same device, and the xattr read is the
/// path that works on 27.0.1. Blocks (pathleak + one grant
/// per container); background queue only.
func wtWqScanContainers(root: String, logTag: String) -> [WTScannedContainer] {
    let children = wtPathleakChildren(root) ?? []
    let appMap = wtApplicationContainerMap()
    var scanned: [WTScannedContainer] = []
    var identified = 0
    for child in children {
        let identifier = wtBundleID(forContainerPath: child, in: appMap)
            ?? wtContainerIdentifier(atPath: child)
        if identifier != nil { identified += 1 }
        scanned.append(WTScannedContainer(path: child, identifier: identifier))
    }
    print("\(logTag) wq scan of \(root): \(children.count) container(s) enumerated, \(identified) identified by bundle ID")
    return scanned
}

/// Identifier read under an already-consumed grant (no grant
/// of its own): containermanager xattr, then metadata plist
/// MCMMetadataIdentifier (both names), then the sole
/// <bundleID>.plist in Library/Preferences. Same evidence
/// order as wtContainerIdentifier, minus the worse_query
/// grant — the BlobSwap+hotd0g scan grants per container
/// itself and must not depend on the wq escape.
private func wtIdentifierUnderGrant(atPath path: String) -> String? {
    var buf = [CChar](repeating: 0, count: 512)
    if getxattr(path, "com.apple.containermanager.identifier", &buf, 511, 0, 0) > 0 {
        return String(cString: buf)
    }
    for name in [".com.apple.mobile_container_manager.metadata.plist",
                 "com.apple.mobile_container_manager.metadata.plist"] {
        let filePath = (path as NSString).appendingPathComponent(name)
        if let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dict = plist as? [String: Any],
           let identifier = dict["MCMMetadataIdentifier"] as? String,
           !identifier.isEmpty {
            return identifier
        }
    }
    let preferencesPath = (path as NSString).appendingPathComponent("Library/Preferences")
    if let names = try? FileManager.default.contentsOfDirectory(atPath: preferencesPath) {
        let candidates = names.compactMap { name -> String? in
            guard name.hasSuffix(".plist"), !name.hasPrefix(".") else { return nil }
            let base = String(name.dropLast(".plist".count))
            guard base.contains("."),
                  !base.hasPrefix("com.apple."),
                  !base.hasPrefix("group.") else { return nil }
            return base
        }
        if candidates.count == 1 { return candidates.first }
    }
    return nil
}

/// Strict bundle-ID shape for sweep-path candidates:
/// dot-separated labels of letters/digits/hyphens, at
/// least two labels, first label alphabetic, no label
/// starting or ending with a hyphen. File extensions and
/// system domains never qualify.
private func wtIsBundleIDShaped(_ value: String) -> Bool {
    let labels = value.split(separator: ".", omittingEmptySubsequences: false)
    guard labels.count >= 2 else { return false }
    let rejectedLast: Set<String> = ["plist", "db", "sqlite", "sqlite3", "json",
                                     "xml", "log", "txt", "dat", "bin", "cookies",
                                     "binarycookies", "storedata", "app", "appex"]
    if let last = labels.last, rejectedLast.contains(last.lowercased()) {
        return false
    }
    for (index, label) in labels.enumerated() {
        guard !label.isEmpty, !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
        for character in label {
            guard character.isLetter || character.isNumber || character == "-" else { return false }
            if index == 0, character.isNumber { return false }
        }
    }
    return true
}

/// Identifier from the sweep path NAMES inside one
/// container — no grant at all. The hotd0g inode sweep
/// already names paths inside every container (device Log
/// 2026-12-13 build 6b0aaa95: 214 Application containers
/// enumerated), and an app's own bundle ID is written into
/// its container layout by the system:
///
///   Library/Preferences/<bundleID>.plist        (weight 5)
///   Library/Caches/<bundleID>/…                 (weight 4)
///   Library/HTTPStorages/<bundleID>/…           (weight 4)
///   Library/Application Support/<bundleID>/…    (weight 3)
///   Library/WebKit/<bundleID>/…                 (weight 3)
///   Library/SplashBoard/Snapshots/<bundleID>…   (weight 3)
///   Library/Preferences/ByHost/<bundleID>.…     (weight 2)
///   any other bundle-ID-shaped component        (weight 1)
///
/// com.apple.* is system noise and never a candidate.
/// group.* counts only in AppGroup containers (there it IS
/// the identifier). Candidates are scored; extension IDs
/// (<bundleID>.widget) fold into their parent candidate.
/// One dominant candidate wins; a tie or a weak-only
/// signal stays nil — ambiguous is reported, never guessed.
private func wtIdentifierFromSweepPaths(_ relativePaths: [String],
                                        allowGroupID: Bool) -> String? {
    var scores: [String: Int] = [:]
    func add(_ raw: String, weight: Int) {
        var candidate = raw
        if candidate.hasSuffix(".plist") {
            candidate = String(candidate.dropLast(".plist".count))
        }
        // SplashBoard snapshot dirs: "<bundleID> - {DEFAULT GROUP}"
        if let range = candidate.range(of: " - {") {
            candidate = String(candidate[..<range.lowerBound])
        }
        guard wtIsBundleIDShaped(candidate),
              !candidate.hasPrefix("com.apple.") else { return }
        if candidate.hasPrefix("group."), !allowGroupID { return }
        scores[candidate, default: 0] += weight
    }
    for relativePath in relativePaths {
        let parts = relativePath.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { continue }
        if parts.count >= 3, parts[0] == "Library" {
            switch parts[1] {
            case "Preferences":
                if parts[2] == "ByHost", parts.count >= 4 {
                    // <bundleID>.<hostUUID>.plist
                    let name = parts[3].hasSuffix(".plist")
                        ? String(parts[3].dropLast(".plist".count)) : parts[3]
                    let labels = name.split(separator: ".")
                    if labels.count >= 3 {
                        add(labels.dropLast().joined(separator: "."), weight: 2)
                    }
                } else {
                    add(parts[2], weight: 5)
                }
                continue
            case "Caches", "HTTPStorages":
                add(parts[2], weight: 4)
                continue
            case "Application Support", "WebKit":
                add(parts[2], weight: 3)
                continue
            case "SplashBoard":
                if parts.count >= 4, parts[2] == "Snapshots" {
                    add(parts[3], weight: 3)
                    continue
                }
            default:
                break
            }
        }
        // Weak generic signal: any bundle-ID-shaped
        // component below the container root.
        for part in parts.dropFirst() {
            add(part, weight: 1)
        }
    }
    guard !scores.isEmpty else { return nil }
    // Fold extension IDs into a parent candidate that is
    // also present (<bundleID>.widget -> <bundleID>).
    for candidate in Array(scores.keys) {
        let parents = scores.keys.filter {
            $0 != candidate && candidate.hasPrefix($0 + ".")
        }
        if let parent = parents.max(by: { $0.count < $1.count }) {
            scores[parent, default: 0] += scores[candidate] ?? 0
            scores[candidate] = nil
        }
    }
    let ranked = scores.sorted { $0.value > $1.value }
    guard let top = ranked.first, top.value >= 3 else { return nil }
    if ranked.count > 1, ranked[1].value >= top.value {
        return nil // ambiguous — honest nil
    }
    return top.key
}

/// The BlobSwap+hotd0g container scan (user order
/// 2026-12-13, replacing the wq/Normal scan for WorkFile).
///
/// Enumeration: the hotd0g inode sweep already names hidden
/// paths (device Log: 31402 paths, 2459 under other apps'
/// data containers); direct children of `root` are derived
/// from those paths, so no grant on the containers root is
/// needed — that root grant is exactly what BlobSwap was
/// refused (bootstrap NSPOSIXErrorDomain 1).
///
/// Identification, per container, for ALL apps, in order:
/// 1. sweep-path names (wtIdentifierFromSweepPaths) — no
///    grant; device Log build 6b0aaa95 showed fid grants on
///    Application containers refused (fid=0 of 214) and
///    BlobSwap bootstrap failing on every container, while
///    the sweep itself already names the paths inside.
/// 2. hotd0g fid grant on the container + identifier read
///    under it (proven on AppGroup: fid=99 of 99).
/// 3. BlobSwap grant on that one container + read again,
///    with a circuit breaker: the first denied bootstrap
///    stops BlobSwap attempts for the rest of the scan
///    instead of spamming the Log 214 times.
/// A container no route identifies stays identifier=nil —
/// listed honestly, never guessed from its UUID folder.
///
/// Blocks (deep sweep once per process + grant attempts
/// only for containers the sweep names could not
/// identify); background only. `progress` reports the
/// deep sweep (fraction, tried, cap, matched, elapsed)
/// about every 2s for the UI; the shim Logs the same.
///
/// Deep, not shallow: the shallow sweep stops at inode
/// 1.2M and named only ~11 paths per Application
/// container on device (sweep-path identification = 1 of
/// 214). The deep sweep covers the full inode range up
/// to a fresh-file baseline (32.7M there), so the
/// Library/Preferences/<bundleID>.plist inside each
/// container is named and identification can complete.
/// NO time limit (user order 2026-12-13: the 175s budget
/// cut his scan at 193 of ~300 containers; how long it
/// takes depends on how many apps the iPhone has, ~6-7
/// minutes on his, and that is fine — it just needs
/// scanning time, with progress so it never looks hung).
/// One sweep of the Containers parent serves both the
/// Application and AppGroup roots from the shim cache.
///
/// `targetBundleID` (Deploy): checked against the paths
/// collected so far about every 2 seconds; the moment a
/// container under `root` is identified as the target,
/// the sweep stops and identification finishes from what
/// was collected — no waiting for the full scan. If the
/// target never appears, the scan runs to completion.
/// Without a target (App Data list) it always scans to
/// completion. An early-stopped partial is never cached
/// as a complete sweep (shim guarantee).
func wtHotd0gScanContainers(
    root: String, logTag: String,
    targetBundleID: String? = nil,
    progress: ((Double, UInt64, UInt64, UInt64, Double) -> Void)? = nil
) -> [WTScannedContainer] {
    let canonicalRoot = canonicalScanPath(root)
    _ = WTHotd0g.connect()
    let deepRoot = canonicalRoot.contains("/Containers/")
        ? "/private/var/mobile/Containers"
        : canonicalRoot
    let allowGroupID = canonicalRoot.contains("/Shared/AppGroup")
    // Early-stop check, run by the shim about every 2s on
    // the paths collected so far: only containers whose
    // paths mention the target at all are grouped and
    // identified (cheap), and the same weighted voting as
    // the final identification decides — an exact target
    // identification stops the sweep immediately.
    var targetFoundEarly = false
    let deepPaths = WTHotd0g.deepSweepPaths(
        under: deepRoot, progress: progress,
        shouldStop: targetBundleID.map { target in
            { (snapshot: [String]) -> Bool in
                var relativeByChild: [String: [String]] = [:]
                for path in snapshot where path.contains(target) {
                    guard path.hasPrefix(canonicalRoot + "/") else { continue }
                    let rest = String(path.dropFirst(canonicalRoot.count + 1))
                    let parts = rest.split(separator: "/", maxSplits: 1)
                    guard let first = parts.first, !first.isEmpty,
                          parts.count > 1 else { continue }
                    relativeByChild[String(first), default: []]
                        .append(String(parts[1]))
                }
                for (_, relative) in relativeByChild {
                    if wtIdentifierFromSweepPaths(relative,
                                                  allowGroupID: allowGroupID) == target {
                        targetFoundEarly = true
                        print("\(logTag) target \(target) identified mid-scan — stopping the sweep early")
                        return true
                    }
                }
                return false
            }
        })
    if targetFoundEarly {
        print("\(logTag) sweep stopped early with target \(targetBundleID ?? "") found; identifying from \(deepPaths.count) collected path(s)")
    }
    let paths = deepPaths.filter { $0.hasPrefix(canonicalRoot + "/") }
    // Diagnostics: what shape the named paths actually
    // have — depth histogram + first samples, so a device
    // Log proves whether Preferences plists are in reach.
    var depthCounts: [Int: Int] = [:]
    for path in paths {
        let depth = path.dropFirst(canonicalRoot.count + 1)
            .split(separator: "/").count
        depthCounts[depth, default: 0] += 1
    }
    let depthSummary = depthCounts.keys.sorted()
        .map { "depth\($0)=\(depthCounts[$0] ?? 0)" }
        .joined(separator: " ")
    print("\(logTag) deep sweep paths under \(canonicalRoot): \(paths.count) (\(depthSummary))")
    for sample in paths.prefix(20) {
        print("\(logTag) sweep sample: \(sample.dropFirst(canonicalRoot.count + 1))")
    }
    var relativeByChild: [String: [String]] = [:]
    for path in paths {
        let rest = String(path.dropFirst(canonicalRoot.count + 1))
        let parts = rest.split(separator: "/", maxSplits: 1)
        guard let first = parts.first, !first.isEmpty else { continue }
        let child = canonicalRoot + "/" + String(first)
        if parts.count > 1 {
            relativeByChild[child, default: []].append(String(parts[1]))
        } else if relativeByChild[child] == nil {
            relativeByChild[child] = []
        }
    }
    let sorted = relativeByChild.keys.sorted()
    print("\(logTag) hotd0g scan of \(canonicalRoot): \(paths.count) sweep path(s) -> \(sorted.count) container(s)")
    var scanned: [WTScannedContainer] = []
    var viaSweepPath = 0, viaFid = 0, viaBlobSwap = 0, unidentified = 0
    var blobSwapBroken = false
    // Deploy only needs its target: if the sweep names
    // already identified it, skip the per-container grant
    // fallback for everyone else instead of spending
    // minutes granting containers nobody asked about.
    let targetSweepIdentified = targetBundleID.map { target in
        sorted.contains {
            wtIdentifierFromSweepPaths(relativeByChild[$0] ?? [],
                                       allowGroupID: allowGroupID) == target
        }
    } ?? false
    if targetSweepIdentified {
        print("\(logTag) target \(targetBundleID ?? "") already identified from sweep paths — skipping grant fallback for other containers")
    }
    for child in sorted {
        var identifier = wtIdentifierFromSweepPaths(relativeByChild[child] ?? [],
                                                    allowGroupID: allowGroupID)
        if identifier != nil {
            viaSweepPath += 1
        } else if targetSweepIdentified {
            // Left unidentified on purpose (see above).
        } else {
            let fid = WTHotd0g.grantViaFid(path: child)
            if fid.ok {
                identifier = wtIdentifierUnderGrant(atPath: child)
                if identifier != nil { viaFid += 1 }
            }
        }
        if identifier == nil, !blobSwapBroken {
            switch WFBlobSwap.grantBlockingDetailed(path: child) {
            case .granted:
                identifier = wtIdentifierUnderGrant(atPath: child)
                if identifier != nil { viaBlobSwap += 1 }
            case .denied, .unsupportedPath:
                // Bootstrap refused (device: every time).
                // One failure is the answer for this scan —
                // do not retry it per container.
                blobSwapBroken = true
                print("\(logTag) BlobSwap bootstrap denied — circuit breaker on, skipping BlobSwap for the rest of this scan")
            }
        }
        if identifier == nil { unidentified += 1 }
        scanned.append(WTScannedContainer(path: child, identifier: identifier))
    }
    print("\(logTag) hotd0g scan \(canonicalRoot): \(sorted.count) container(s), identified sweep-path=\(viaSweepPath) fid=\(viaFid) blobswap=\(viaBlobSwap) unidentified=\(unidentified)")
    return scanned
}

/// Human-friendly byte size for container/file rows.
func wtFormatSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}


/// One installed app as the official app list knows it:
/// display name + bundle ID + data container path. This is
/// the bundle-ID-based system WorkFile was missing — its
/// page listed nothing and its deploy scan named UUID
/// folders from metadata plists that do not read on iOS 27.
/// Rows come from LSApplicationWorkspace (no grant needed);
/// a proxy without a data container is still listed with an
/// empty path so the bundle ID is visible, and Deploy's
/// lookup reports the miss honestly instead of guessing a
/// folder. Name falls back localizedName -> itemName ->
/// bundle ID, never a UUID.
struct WTInstalledApp: Identifiable {
    let bundleID: String
    let name: String
    let containerPath: String
    var id: String { bundleID }
}

func wtInstalledApps(
    progress: ((Double, UInt64, UInt64, UInt64, Double) -> Void)? = nil
) -> [WTInstalledApp] {
    guard let proxies = wtApplicationProxies(), !proxies.isEmpty else {
        // Device Log 2026-12-13 (iOS 27.0.1): the official
        // list can answer with zero apps. Fall back to the
        // worse_query scan App Data Normal uses — pathleak
        // enumeration + xattr identifier — so the WorkFile
        // list still shows bundle IDs, never UUID folders.
        // Display name is the bundle ID here; the scan has
        // no localized name to offer and none is invented.
        print("[containers] installed-app list: official list empty — falling back to the BlobSwap+hotd0g container scan")
        let scanned = wtHotd0gScanContainers(
            root: "/private/var/mobile/Containers/Data/Application",
            logTag: "[AppData][WorkFile]", progress: progress)
        var seen = Set<String>()
        var apps: [WTInstalledApp] = []
        for container in scanned {
            guard let bundleID = container.identifier,
                  seen.insert(bundleID).inserted else { continue }
            apps.append(WTInstalledApp(bundleID: bundleID, name: bundleID, containerPath: container.path))
        }
        apps.sort { $0.bundleID.localizedCaseInsensitiveCompare($1.bundleID) == .orderedAscending }
        print("[containers] installed apps via hotd0g scan: \(apps.count) listed by bundle ID")
        return apps
    }
    var apps: [WTInstalledApp] = []
    var seen = Set<String>()
    var noBundleID = 0
    var noContainer = 0
    for proxy in proxies {
        guard proxy.responds(to: Selector("bundleIdentifier")),
              let bundleID = proxy.value(forKey: "bundleIdentifier") as? String,
              !bundleID.isEmpty else {
            noBundleID += 1
            continue
        }
        guard seen.insert(bundleID).inserted else { continue }
        var name = bundleID
        for key in ["localizedName", "itemName", "localizedShortName"] {
            if proxy.responds(to: Selector(key)),
               let value = proxy.value(forKey: key) as? String,
               !value.isEmpty {
                name = value
                break
            }
        }
        var containerPath = ""
        if proxy.responds(to: Selector("dataContainerURL")),
           let path = (proxy.value(forKey: "dataContainerURL") as? NSURL)?.path,
           !path.isEmpty {
            containerPath = canonicalScanPath(path)
        } else {
            noContainer += 1
        }
        apps.append(WTInstalledApp(bundleID: bundleID, name: name, containerPath: containerPath))
    }
    apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    print("[containers] installed apps: \(apps.count) listed by bundle ID (\(noBundleID) without bundle ID, \(noContainer) without data container)")
    return apps
}
