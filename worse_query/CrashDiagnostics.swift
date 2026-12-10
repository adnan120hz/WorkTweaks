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
    /// Ordered candidate roots, tried in order until one grants.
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
        // Try each candidate root in order until one grants.
        // Every attempt is logged with its code so the Log shows
        // exactly which candidate resolved.
        var lastCode: Int64 = -1
        var tried: [String] = []
        var resolved: (root: String, handle: Int64)?
        for root in Self.diagRoots {
            let handle = consumeExtension(root)
            print("[Jetsam] grant for \(root) -> \(handle)")
            tried.append("\(root) (code \(handle))")
            if handle <= 0 {
                lastCode = handle
                continue
            }
            resolved = (root, handle)
            print("[Jetsam] resolved \(root)")
            break
        }
        guard let resolved else {
            finishBlocked("The DiagnosticReports directory could not be opened. Tried: \(tried.joined(separator: "; ")). Last grant code \(lastCode). Nothing was read or written — the exact grant results are in the Log.")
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
