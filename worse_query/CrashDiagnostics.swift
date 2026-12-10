import Foundation
import Combine
import Darwin

// MARK: - Jetsam & crash diagnostics
//
// Lists the diagnostic reports iOS writes when it kills or
// crashes an app, and deletes them to free space. Read-only
// except for the explicit Clean All action, which deletes
// ONLY the listed report files.
//
// ROOT CAUSE (fixed 2026-12-10, fix round 4 item 20): the old
// primary candidate was wrong on EVERY iOS version, not just
// 27.0.1 — the "Apple moved it in 27" story was a misdiagnosis
// of the -255:
//   The old path spelled
//   .../systemgroup.com.apple.osanalytics/Library/Logs/
//   DiagnosticReports. That directory does not exist. On iOS 17
//   and later Apple added a SECOND crash-report store — the
//   "DataVault" — at
//   .../systemgroup.com.apple.osanalytics/DiagnosticsReports
//   (note the spelling: DiagnosticsReports, with an 's', and
//   directly under the group root, with no Library/Logs/
//   prefix). Per the pymobiledevice3 maintainer it holds the
//   bug_type 309 crash reports — the ones Settings → Analytics
//   Data shows but the old AFC CrashReporter listing does not.
//   The old spelling therefore returned ENOENT (-255) on every
//   version that has the store, and on older versions the store
//   simply does not exist yet.
//   The /var/mobile/Library/Logs/CrashReporter fallbacks are the
//   real on-disk location of the classic store (DiagnosticLogs),
//   but /var/mobile/Library is not a container, so the
//   container-query escape can never grant it (-5/-6): the
//   mechanism only ever grants container-managed paths (app
//   containers, App Groups, SystemGroup containers — the
//   osanalytics group is one of the few containermanagerd hands
//   a read-write token for without an entitlement check).
//
// FIX: the candidate chain now leads with the real DataVault
// path (both spellings, plus the old Library/Logs spelling as
// a harmless legacy try), keeping DiagnosticLogs / CrashReporter
// as logged fallbacks. Jetsam events (bug_type 298) are filed
// in DiagnosticLogs, which this escape cannot open — so this
// list may not include them; the About card says so. Deleting
// from the DataVault is unproven on device (read/copy via
// backup is the documented route; delete needs a jailbreak
// there) — Clean All still attempts it only under a read-write
// grant and reports the deleted count honestly, so a device
// test will show whether the grant's write access reaches it.
//
// ROUND 5 (2026-12-10, re-check): the round-4 fix did NOT
// resolve the error on device — Jetsam & Crash still errors
// exactly as before. The remaining root cause is the same
// trap round 4 fell into for powerlog, one level up: the
// pymobiledevice3 path is a BACKUP-DOMAIN spelling
// (SystemGroupDomain-systemgroup.com.apple.osanalytics +
// relative path DiagnosticsReports), and a backup domain is
// named by group identifier whatever the on-disk directory
// is called. Powerlog proved the on-disk name can be a UUID
// instead of the identifier — the literal
// .../systemgroup.com.apple.osanalytics/DiagnosticsReports
// then fails the lstat pre-check in worse_query.m with
// ENOENT (-255) on every candidate that spells the group by
// identifier, and the /var/mobile/Library fallbacks fail
// -5/-6 as before, so the page errors identically. The
// identifier spelling is kept only as a static fallback:
// the store is now DISCOVERED first, exactly the way
// BatteryDiagnostics discovers the powerlog directory —
// enumerate the SystemGroup parent (parentdir grant, the
// mechanism Thermal's device test just proved on 27.0.1),
// match the osanalytics group by directory name or by its
// containermanager identifier xattr, or any child holding a
// DiagnosticsReports layout, falling back to the fork's
// pathleak scan of the parent when the parent grant is
// refused. Discovery finds the store under either on-disk
// name, and the Log shows which root resolved. If discovery
// finds the group but no store layout, or finds the store
// but its grant is refused, the blocked message says exactly
// that instead of the old generic error.
//
// Access follows the app's fork pattern: a sandbox extension
// is consumed on the DiagnosticReports DIRECTORY through the
// same consumeExtension wrapper every other feature uses.
// The grant is taken per operation and released afterwards.
// Writability is checked on the directory itself: when the
// grant does not include write access the page shows
// read-only mode and Clean All stays disabled.
//
// performLoad stores the root that resolved (resolvedRoot) and
// every later operation — preview, share, Clean All — grants
// that same root, so a listed report never points at a dead path.
//
// Fail-safe, like the rest of the app: a refused grant
// produces an honest blocked state listing the candidates
// tried and the last grant code, and nothing outside the
// listed report files is ever touched.

enum CrashKind: String {
    case jetsam = "Jetsam"
    case crash = "Crash"
    case panic = "Panic"
    case generic = "System Event"

    var systemImage: String {
        switch self {
        case .jetsam: return "xmark.octagon.fill"
        case .crash: return "exclamationmark.triangle.fill"
        case .panic: return "bolt.fill"
        case .generic: return "doc.fill"
        }
    }
}

struct CrashReport: Identifiable {
    let id: String
    let path: String
    let fileName: String
    let date: Date
    let size: Int64
    let bugType: String
    let kind: CrashKind
    /// App or process name from the .ips header.
    let title: String
    let subtitle: String
    /// Names of the processes Jetsam killed (first 3).
    let killedNames: [String]
    /// Crash detail: procName / exception / signal / indicator.
    let exceptionDetail: String?
}

final class CrashDiagnostics: ObservableObject {
    /// Parent of every SystemGroup container (identifier-named
    /// dirs AND UUID-named dirs). Enumerated at load time to
    /// find the osanalytics store — its directory name cannot
    /// be spelled as a constant (see the round-5 note above).
    static let systemGroupParent = "/private/var/containers/Shared/SystemGroup"
    /// The osanalytics system-group identifier, matched by
    /// directory name or by the containermanager identifier
    /// xattr — never assumed to be the on-disk directory name.
    static let osanalyticsGroupID = "systemgroup.com.apple.osanalytics"
    /// Relative layouts of the report store inside the
    /// osanalytics group root, in order. DiagnosticsReports
    /// (with an 's') is the pymobiledevice3 DataVault spelling.
    static let diagRelativeLayouts = ["DiagnosticsReports", "DiagnosticReports", "Library/Logs/DiagnosticReports"]

    /// Ordered candidate roots, tried in order until one grants.
    /// These are only the STATIC fallbacks now: the discovered
    /// SystemGroup store (see discoverDiagRoot) is tried first.
    /// (1) The iOS 17+ DataVault store, directly under the
    /// osanalytics group root: DiagnosticsReports (that exact
    /// spelling — the pymobiledevice3 maintainer's path for the
    /// bug_type 309 reports). (2) The same dir spelled
    /// DiagnosticReports, in case the 's' spelling is the typo
    /// and not the other way round — one grant attempt settles
    /// it, and the Log shows which spelling resolved. (3) The
    /// old Library/Logs/DiagnosticReports spelling, kept as a
    /// legacy try. (4) The classic store, DiagnosticLogs under
    /// /var/mobile/Library/Logs/CrashReporter — the real on-disk
    /// location, but not a container, so the escape is expected
    /// to refuse the grant (-5/-6); tried and logged anyway.
    /// (5) Its parent CrashReporter directory. Retired under a
    /// fallback root is only read when present, never assumed.
    static let diagRoots: [String] = [
        "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.osanalytics/DiagnosticsReports",
        "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.osanalytics/DiagnosticReports",
        "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.osanalytics/Library/Logs/DiagnosticReports",
        "/private/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs",
        "/private/var/mobile/Library/Logs/CrashReporter",
    ]
    /// The SystemGroup root (first candidate), kept for callers
    /// that only need the canonical location.
    static let diagRoot = diagRoots[0]
    static let retiredSubdir = "Retired"

    enum LoadState {
        case idle
        case loading
        case ready
        case blocked(String)
    }

    @Published var state: LoadState = .idle
    @Published var reports: [CrashReport] = []
    @Published var canWrite = false
    @Published var isLoading = false
    @Published var isCleaning = false
    @Published var lastResult: String?

    /// The candidate root that granted during the last load.
    /// Every per-operation grant (preview / share / Clean All)
    /// uses this root, so a listed report never points at a
    /// dead path. Nil before the first successful load.
    private var resolvedRoot: String?

    /// The crash-report store found by enumerating the
    /// SystemGroup parent, when discovery succeeded. Tried
    /// first on every load; nil until the first successful
    /// discovery. Kept in memory only — a relaunch
    /// rediscovers.
    private var discoveredRoot: String?
    /// The slow pathleak fallback runs at most once per page
    /// lifetime: it scans the full inode range like the App
    /// Data scan, so retrying it on every tap would burn
    /// minutes.
    private var didAttemptPathleakDiscovery = false
    /// What discovery found (or failed to find), in one line —
    /// included in the blocked message so the page reports the
    /// true cause instead of the old generic error.
    private var discoveryNote = ""

    /// The root to grant for a per-operation action: the one
    /// that resolved during load, falling back to the first
    /// (SystemGroup) candidate before any load succeeded.
    private var operationRoot: String { resolvedRoot ?? Self.diagRoot }

    // MARK: Load

    func load() {
        guard !isLoading else { return }
        isLoading = true
        state = .loading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.performLoad()
            DispatchQueue.main.async { self.isLoading = false }
        }
    }

    private func performLoad() {
        // Discover the real crash-report store first: its
        // SystemGroup directory may be UUID-named, so no
        // constant can spell it. A cached discovery is reused;
        // otherwise the static chain is all there is.
        if discoveredRoot == nil {
            let found = Self.discoverDiagRoot(pathleakAllowed: !didAttemptPathleakDiscovery)
            discoveredRoot = found.root
            if found.didPathleak { didAttemptPathleakDiscovery = true }
            discoveryNote = found.note
            if discoveredRoot == nil {
                print("[Jetsam] discovery found no crash-report store — static candidates only")
            }
        }
        let candidates = (discoveredRoot.map { [$0] } ?? []) + Self.diagRoots.filter { $0 != discoveredRoot }

        // Try each candidate root in order until one grants.
        // Every attempt is logged with its code so the Log shows
        // exactly which candidate resolved.
        var lastCode: Int64 = -1
        var discoveredCode: Int64?
        var tried: [String] = []
        var resolved: (root: String, handle: Int64)?
        for root in candidates {
            let handle = consumeExtension(root)
            print("[Jetsam] grant for \(root) -> \(handle)")
            tried.append("\(root) (code \(handle))")
            if root == discoveredRoot { discoveredCode = handle }
            if handle <= 0 {
                lastCode = handle
                continue
            }
            resolved = (root, handle)
            print("[Jetsam] resolved \(root)")
            break
        }
        guard let resolved else {
            // Say which half failed, not just that it failed:
            // a store that was found but refused its grant is a
            // different cause from a store that was never found.
            let cause: String
            if let discovered = discoveredRoot, let code = discoveredCode {
                cause = "Discovery found the crash-report store at \(discovered), but its grant was refused (code \(code))."
            } else {
                cause = "The crash-report store could not be found. \(discoveryNote)"
            }
            finishBlocked("\(cause) Tried: \(tried.joined(separator: "; ")). Last grant code \(lastCode). Nothing was read or written — the exact grant results are in the Log.")
            return
        }
        defer { releaseExtension(resolved.handle) }
        self.resolvedRoot = resolved.root

        let fm = FileManager.default
        guard fm.fileExists(atPath: resolved.root) else {
            finishBlocked("DiagnosticReports was not found at \(resolved.root). Nothing was read or written.")
            return
        }
        let writable = fm.isWritableFile(atPath: resolved.root)
        print("[Jetsam] \(resolved.root) writable: \(writable)")

        var found: [CrashReport] = []
        for dir in [resolved.root, (resolved.root as NSString).appendingPathComponent(Self.retiredSubdir)] {
            guard let children = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for child in children {
                let full = (dir as NSString).appendingPathComponent(child)
                guard Self.isReportFile(name: child, path: full) else { continue }
                guard let attrs = try? fm.attributesOfItem(atPath: full),
                      let size = attrs[.size] as? Int64,
                      let date = attrs[.modificationDate] as? Date else { continue }
                if let report = Self.parseReport(at: full, fileName: child, date: date, size: size) {
                    found.append(report)
                }
            }
        }
        found.sort { $0.date > $1.date }
        print("[Jetsam] \(found.count) report(s) listed")
        DispatchQueue.main.async {
            self.reports = found
            self.canWrite = writable
            self.state = .ready
        }
    }

    private func finishBlocked(_ message: String) {
        print("[Jetsam] blocked: \(message)")
        DispatchQueue.main.async {
            self.state = .blocked(message)
        }
    }

    // MARK: Discovery

    /// Find the real crash-report store by enumerating the
    /// SystemGroup parent, the same way BatteryDiagnostics
    /// finds the powerlog directory — the osanalytics group
    /// directory on disk may be UUID-named (like powerlog)
    /// rather than spelled with its group identifier, so no
    /// constant can spell it. Returns the store root plus a
    /// one-line note of what discovery found, and whether the
    /// slow pathleak fallback ran.
    ///
    /// Fast path: a parentdir grant on the SystemGroup parent
    /// (consumeExtension + contentsOfDirectory — the same
    /// mechanism Battery's discovery uses, device-proven on
    /// 27.0.1). The grant covers the whole subtree, so the
    /// layout probe below each child reads true.
    ///
    /// Slow path: when the parent grant is refused, the fork's
    /// pathleak scan of the parent (wtPathleakChildren — the
    /// same scan App Data uses, minutes over the full inode
    /// range) lists the children without any grant, and each
    /// child's store layout is then probed with its own short
    /// grant. Runs at most once per page lifetime (see
    /// didAttemptPathleakDiscovery) — the caller gates it.
    private static func discoverDiagRoot(pathleakAllowed: Bool) -> (root: String?, note: String, didPathleak: Bool) {
        let fm = FileManager.default

        let parentHandle = consumeExtension(systemGroupParent)
        print("[Jetsam] discovery: parentdir grant for \(systemGroupParent) -> \(parentHandle)")
        if parentHandle > 0 {
            defer { releaseExtension(parentHandle) }
            guard let children = try? fm.contentsOfDirectory(atPath: systemGroupParent) else {
                print("[Jetsam] discovery: parent granted but its listing failed")
                return (nil, "SystemGroup parent granted (code \(parentHandle)) but its listing failed.", false)
            }
            print("[Jetsam] discovery: \(children.count) SystemGroup child(ren) listed")
            let found = Self.matchDiagRoot(children: children, underGrant: true)
            if found.root != nil {
                return (found.root, found.note, false)
            }
            return (nil, "SystemGroup parent granted (code \(parentHandle)); \(children.count) child(ren) listed, none is the osanalytics store.", false)
        }

        guard pathleakAllowed else {
            print("[Jetsam] discovery: parentdir grant refused (\(parentHandle)); pathleak fallback already tried once — not retrying")
            return (nil, "SystemGroup parent grant refused (code \(parentHandle)); pathleak fallback already tried once.", false)
        }
        print("[Jetsam] discovery: parentdir grant refused (\(parentHandle)) — falling back to pathleak scan of \(systemGroupParent) (slow, like the App Data scan)")
        guard let children = wtPathleakChildren(systemGroupParent) else {
            print("[Jetsam] discovery: pathleak scan failed")
            return (nil, "SystemGroup parent grant refused (code \(parentHandle)) and the pathleak scan failed.", true)
        }
        print("[Jetsam] discovery: pathleak found \(children.count) SystemGroup child(ren)")
        let found = Self.matchDiagRoot(children: children, underGrant: false)
        if found.root != nil {
            return (found.root, found.note, true)
        }
        return (nil, "SystemGroup parent grant refused (code \(parentHandle)); pathleak listed \(children.count) child(ren), none is the osanalytics store.", true)
    }

    /// Two-pass match over SystemGroup children. `children`
    /// are bare names when listed under a parent grant, full
    /// paths when they came from pathleak. Pass 1: the
    /// osanalytics group itself, by directory name or by its
    /// containermanager identifier xattr. Pass 2: any child
    /// holding a report-store layout directory. A store found
    /// by pass 2 is resolved even when it holds no report
    /// files yet — an empty real store lists zero reports, it
    /// does not error — but a store holding reports wins over
    /// an empty one. Always returns a note; root is nil when
    /// no store was found (including when the group itself was
    /// found but holds no store layout, which the note says).
    private static func matchDiagRoot(children: [String], underGrant: Bool) -> (root: String?, note: String) {
        // Normalise to full paths.
        let full = children.map { child -> String in
            child.hasPrefix("/") ? child : (systemGroupParent as NSString).appendingPathComponent(child)
        }.filter { !(($0 as NSString).lastPathComponent).hasPrefix(".") }

        // Pass 1: the osanalytics group, by name or identifier.
        for child in full {
            let name = (child as NSString).lastPathComponent
            var isGroup = (name == osanalyticsGroupID)
            if !isGroup, underGrant {
                // Free under the parent grant: no per-child
                // grant needed to read the xattr.
                var buf = [CChar](repeating: 0, count: 512)
                let len = getxattr(child, "com.apple.containermanager.identifier", &buf, 511, 0, 0)
                if len > 0, String(cString: buf) == osanalyticsGroupID {
                    isGroup = true
                }
            }
            if !isGroup { continue }
            if underGrant {
                if let store = Self.storeLayout(inGroupRoot: child) {
                    print("[Jetsam] discovery: osanalytics group at \(child), store at \(store)")
                    return (store, "osanalytics group found at \(child).")
                }
                print("[Jetsam] discovery: osanalytics group found at \(child) but it holds no DiagnosticsReports layout")
                return (nil, "osanalytics group found at \(child), but it holds no DiagnosticsReports folder on this iOS.")
            }
            // Pathleak mode: grant the group dir itself, then
            // probe its layouts under that grant.
            let handle = consumeExtension(child)
            guard handle > 0 else { continue }
            defer { releaseExtension(handle) }
            if let store = Self.storeLayout(inGroupRoot: child) {
                print("[Jetsam] discovery: osanalytics group at \(child), store at \(store) (via pathleak)")
                return (store, "osanalytics group found at \(child).")
            }
            print("[Jetsam] discovery: osanalytics group found at \(child) but it holds no DiagnosticsReports layout")
            return (nil, "osanalytics group found at \(child), but it holds no DiagnosticsReports folder on this iOS.")
        }

        // Pass 2: any child holding a report-store layout.
        // A layout holding report files wins over an empty one.
        var emptyFallback: String?
        for child in full {
            if underGrant {
                guard let store = Self.storeLayout(inGroupRoot: child) else { continue }
                if Self.containsReportFile(atPath: store) {
                    print("[Jetsam] discovery: report store at \(store) (no identifier match — matched by layout)")
                    return (store, "Report store found at \(store) (matched by its DiagnosticsReports folder).")
                }
                if emptyFallback == nil { emptyFallback = store }
            } else {
                // Pathleak mode: the report-file check must run
                // inside the layout grant, so it comes back with
                // the probe — the grant is released before this
                // function returns.
                guard let found = Self.grantedStoreLayout(inGroupRoot: child) else { continue }
                if found.hasReports {
                    print("[Jetsam] discovery: report store at \(found.path) (no identifier match — matched by layout, via pathleak)")
                    return (found.path, "Report store found at \(found.path) (matched by its DiagnosticsReports folder).")
                }
                if emptyFallback == nil { emptyFallback = found.path }
            }
        }
        if let emptyFallback {
            print("[Jetsam] discovery: empty report store at \(emptyFallback) (no identifier match — matched by layout)")
            return (emptyFallback, "Report store found at \(emptyFallback) (matched by its DiagnosticsReports folder).")
        }
        return (nil, "No SystemGroup child is the osanalytics store.")
    }

    /// First report-store layout that exists as a directory
    /// under a group root. Runs under the caller's grant.
    private static func storeLayout(inGroupRoot groupRoot: String) -> String? {
        let fm = FileManager.default
        for layout in diagRelativeLayouts {
            let path = (groupRoot as NSString).appendingPathComponent(layout)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return path
            }
        }
        return nil
    }

    /// First report-store layout that grants as a directory
    /// under a group root, for the pathleak fallback (no
    /// parent grant held), plus whether it already holds
    /// report files — checked inside the grant, before it is
    /// released. A layout that does not exist fails the lstat
    /// pre-check in worse_query.m (-255) before any XPC work,
    /// so probing all three spellings is cheap.
    private static func grantedStoreLayout(inGroupRoot groupRoot: String) -> (path: String, hasReports: Bool)? {
        for layout in diagRelativeLayouts {
            let path = (groupRoot as NSString).appendingPathComponent(layout)
            let handle = consumeExtension(path)
            guard handle > 0 else { continue }
            defer { releaseExtension(handle) }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return (path, Self.containsReportFile(atPath: path))
            }
        }
        return nil
    }

    /// True when a directory holds at least one report file.
    /// Runs under the caller's grant (or under a layout grant
    /// in the pathleak fallback).
    private static func containsReportFile(atPath path: String) -> Bool {
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return children.contains { $0.contains(".ips") || $0.hasSuffix(".crash") || $0.hasSuffix(".panic") }
    }

    // MARK: Scan

    private static func isReportFile(name: String, path: String) -> Bool {
        guard name.contains(".ips") || name.hasSuffix(".crash") || name.hasSuffix(".panic") else {
            return false
        }
        // Regular files only (lstat check — no symlinks, no dirs).
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFREG
    }

    // MARK: Parse

    /// Read the first 256 KB of a report and parse its JSON
    /// header (line 1) and body. The body may be truncated, so
    /// body fields are best-effort — a header-only parse still
    /// produces a usable row.
    private static func parseReport(at path: String, fileName: String, date: Date, size: Int64) -> CrashReport? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 256 * 1024)) ?? Data()
        guard !head.isEmpty else { return nil }

        var header: [String: Any] = [:]
        var body: [String: Any] = [:]
        if let newline = head.firstIndex(of: 0x0A) {
            let headerData = head[..<newline]
            header = (try? JSONSerialization.jsonObject(with: headerData) as? [String: Any]) ?? [:]
            let bodyData = head[head.index(after: newline)...]
            body = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
        } else {
            header = (try? JSONSerialization.jsonObject(with: head) as? [String: Any]) ?? [:]
        }

        let bugType = (header["bug_type"] as? String)
            ?? (header["bug_type"] as? NSNumber).map { "\($0.intValue)" }
            ?? ""
        let appName = (header["app_name"] as? String)
            ?? (header["name"] as? String)
            ?? fileName

        let isJetsam = bugType == "298" || fileName.contains("JetsamEvent")
        let isPanic = bugType == "210" || fileName.contains("panic")
        let isCrash = bugType == "309" || bugType == "109"

        if isJetsam {
            var killed: [String] = []
            if let largest = body["largestProcess"] as? String, !largest.isEmpty {
                killed.append(largest)
            }
            if let processes = body["processes"] as? [[String: Any]] {
                for proc in processes {
                    if let name = proc["name"] as? String, !name.isEmpty, !killed.contains(name) {
                        killed.append(name)
                    }
                    if killed.count >= 3 { break }
                }
            }
            let subtitle = killed.isEmpty
                ? "Jetsam (out of memory) — no killed process named in the report"
                : "Jetsam killed: \(killed.joined(separator: ", "))"
            return CrashReport(id: path, path: path, fileName: fileName, date: date, size: size, bugType: bugType, kind: .jetsam, title: "Jetsam event", subtitle: subtitle, killedNames: killed, exceptionDetail: nil)
        }

        if isCrash {
            let procName = body["procName"] as? String ?? appName
            var detailParts: [String] = []
            if let exception = body["exception"] as? [String: Any] {
                if let type = exception["type"] as? String { detailParts.append("Exception: \(type)") }
                if let signal = exception["signal"] as? String { detailParts.append("Signal: \(signal)") }
            }
            if let termination = body["termination"] as? [String: Any],
               let indicator = termination["indicator"] as? String {
                detailParts.append("Termination: \(indicator)")
            }
            return CrashReport(id: path, path: path, fileName: fileName, date: date, size: size, bugType: bugType, kind: .crash, title: procName, subtitle: "Crash (bug_type \(bugType.isEmpty ? "?" : bugType))", killedNames: [], exceptionDetail: detailParts.isEmpty ? nil : detailParts.joined(separator: "\n"))
        }

        if isPanic {
            return CrashReport(id: path, path: path, fileName: fileName, date: date, size: size, bugType: bugType, kind: .panic, title: appName, subtitle: "System / kernel panic or watchdog", killedNames: [], exceptionDetail: nil)
        }

        return CrashReport(id: path, path: path, fileName: fileName, date: date, size: size, bugType: bugType, kind: .generic, title: appName, subtitle: "System event", killedNames: [], exceptionDetail: nil)
    }

    // MARK: Detail preview + share

    /// First 128 KB of the report as text, for the detail sheet.
    func previewText(for report: CrashReport, completion: @escaping (String) -> Void) {
        // Capture the resolved root before dispatching.
        let root = operationRoot
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = consumeExtension(root)
            guard handle > 0 else {
                DispatchQueue.main.async { completion("Could not open \(report.fileName) (grant refused, code \(handle)).") }
                return
            }
            defer { releaseExtension(handle) }
            guard let fh = FileHandle(forReadingAtPath: report.path),
                  let data = try? fh.read(upToCount: 128 * 1024) else {
                DispatchQueue.main.async { completion("Could not read \(report.fileName).") }
                return
            }
            try? fh.close()
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { completion(text) }
        }
    }

    /// Copy the report into our own temp dir (under a grant) so
    /// the share sheet can export the full file.
    func shareURL(for report: CrashReport, completion: @escaping (URL?) -> Void) {
        // Capture the resolved root before dispatching.
        let root = operationRoot
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = consumeExtension(root)
            guard handle > 0 else {
                print("[Jetsam] share grant refused: \(handle)")
                DispatchQueue.main.async { completion(nil) }
                return
            }
            defer { releaseExtension(handle) }
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(report.fileName)
            try? FileManager.default.removeItem(at: dest)
            guard (try? FileManager.default.copyItem(atPath: report.path, toPath: dest.path)) != nil else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(dest) }
        }
    }

    // MARK: Clean All

    /// Delete ONLY the listed report files under
    /// DiagnosticReports + Retired. Keeps the directory
    /// structure and reports count + freed bytes.
    func cleanAll(completion: @escaping (String) -> Void) {
        guard !isCleaning, canWrite else {
            completion("Clean All is not available — the directory is read-only.")
            return
        }
        isCleaning = true
        let targets = reports
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            // Grant the same root the load resolved — never the
            // dead SystemGroup path when a fallback resolved.
            let root = self.operationRoot
            let handle = consumeExtension(root)
            guard handle > 0 else {
                DispatchQueue.main.async {
                    self.isCleaning = false
                    completion("The sandbox extension was refused (code \(handle)). Nothing was deleted.")
                }
                return
            }
            defer { releaseExtension(handle) }

            var deleted = 0
            var freed: Int64 = 0
            for report in targets {
                do {
                    try FileManager.default.removeItem(atPath: report.path)
                    if !FileManager.default.fileExists(atPath: report.path) {
                        deleted += 1
                        freed += report.size
                    }
                } catch {
                    print("[Jetsam] delete failed for \(report.fileName): \(error)")
                }
            }
            let message = "Deleted \(deleted) report(s), freed \(wtFormatSize(freed)). The folders were kept."
            print("[Jetsam] \(message)")
            DispatchQueue.main.async {
                self.isCleaning = false
                self.lastResult = message
                self.load()
                completion(message)
            }
        }
    }
}
