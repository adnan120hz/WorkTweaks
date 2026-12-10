import Foundation
import Combine
import Darwin

// MARK: - Cache Data Cleaner (manager)
//
// Deletes the cache an app leaves inside its data container,
// in exactly the two places that are safe to empty:
//
//  - Library/Caches  (downloaded images, network responses,
//    temporary databases, processed files)
//  - tmp             (temporary files the system is supposed
//    to clear by itself, but often doesn't)
//
// Nothing else is ever touched: the folders themselves stay in
// place, and Documents and the rest of Library are never
// deleted — emptying those would break the app.
//
// ROOT CAUSE (fixed 2026-12-10, fix round 4 item 20): the old
// clean deleted each top-level entry with a single removeItem
// (unlink) and counted the whole entry failed when that threw.
// Unlinking a FOREIGN file — one another app created — under a
// container grant is the one file operation this app has never
// proven on device: every working writer in the app (Gestalt
// mg_write, App Data's saveText/saveHexData, Deploy's
// writeDataInPlace, AdCacheBlocker's single-file lock) writes
// IN PLACE (open + truncate + write through a FileHandle) and
// never unlinks a foreign file. The only removeItem calls that
// run under a grant anywhere in the app delete files the app
// itself installed (PosterBoard's wallpaper delete, Deploy
// Restore removing a file the deploy created). App Data has no
// delete operation at all. So a cache entry whose unlink is
// refused stayed put with all its bytes, and the cleaner
// reported "0 freed" with no usable diagnosis.
//
// FIX: clearing now uses the proven primitive first. Every
// regular file is TRUNCATED to zero bytes in place (open +
// ftruncate through a FileHandle — the same call App Data and
// Deploy make under their grants), which frees its blocks
// whether or not unlink is allowed; only then is removeItem
// attempted, best-effort, to take the husk away. Directories
// are walked bottom-up so one refusing child cannot block the
// rest of the folder. Symlinks are never followed — the link
// itself is removed, never its target. A top-level entry counts
// as removed when it is gone, emptied when its bytes are freed
// but a 0-byte husk or an empty directory remains, and failed
// only when bytes actually remain. Freed bytes are still
// measured before vs. after, so the number never overstates.
// Every failure is logged with its real error code so the next
// device test can name the cause instead of guessing.
//
// Access uses the same proven machinery as App Data: the
// container list is the shared App Data scan (pathleak), and
// each measure / clean operation runs under ONE short
// consumeExtension grant on the container directory
// (grant → work → release), the fork's own pattern. Sizes are
// measured by walking the folder; cleaning removes the
// folder's top-level contents one by one and counts what
// could not be removed instead of hiding it.
//
// Every step logs with a [CacheCleaner] prefix so a device
// test explains itself in the Log tab.

/// The two cache locations inside a container, in display
/// order. The relative paths are fixed — they are the whole
/// safety contract of this feature.
enum CacheLocation: String, CaseIterable, Identifiable {
    case libraryCaches
    case tmp

    var id: String { rawValue }

    /// Path relative to the container root.
    var relativePath: String {
        switch self {
        case .libraryCaches: return "Library/Caches"
        case .tmp: return "tmp"
        }
    }

    var displayName: String {
        switch self {
        case .libraryCaches: return "Library/Caches"
        case .tmp: return "tmp"
        }
    }
}

struct CacheFolderStat {
    /// The folder exists inside the container.
    var exists: Bool = false
    /// Total size of regular files below the folder.
    var size: Int64 = 0
    /// Number of regular files below the folder.
    var fileCount: Int = 0
}

struct CacheCleanResult {
    /// Bytes freed across the cleaned folders (measured
    /// before vs. after, so it never overstates).
    var freedBytes: Int64 = 0
    /// Top-level entries removed entirely.
    var removedCount: Int = 0
    /// Top-level entries whose bytes were freed (files
    /// truncated to zero) but whose 0-byte husk or empty
    /// directory remains because unlink was refused.
    var emptiedCount: Int = 0
    /// Top-level entries that could not be cleared at all
    /// (bytes remain — in use, protected, or owned by the
    /// system). The per-file error codes are in the Log.
    var failedCount: Int = 0
}

/// Outcome of clearing one top-level cache entry: gone, bytes
/// freed but a husk remains, or bytes remain.
private enum CacheClearOutcome {
    case removed
    case emptied
    case failed
}

final class CacheCleanerManager: ObservableObject {
    @Published var stats: [CacheLocation: CacheFolderStat] = [:]
    @Published var isMeasuring = false
    @Published var isCleaning = false
    @Published var didMeasure = false
    @Published var statusMessage: String?
    @Published var lastResult: CacheCleanResult?

    private var measuredContainerPath: String?

    /// The full path of one cache location inside a container.
    /// Built only from the fixed relative paths above.
    private func folderPath(container: AppContainer, location: CacheLocation) -> String {
        (container.path as NSString).appendingPathComponent(location.relativePath)
    }

    /// Defense in depth before anything is deleted: the path
    /// being emptied must sit strictly inside this container
    /// and must end with one of the two fixed relative paths.
    private func isSafeCachePath(_ path: String, container: AppContainer) -> Bool {
        let standardized = (path as NSString).standardizingPath
        guard standardized.hasPrefix(container.path + "/") else { return false }
        return CacheLocation.allCases.contains {
            standardized == folderPath(container: container, location: $0)
        }
    }

    // MARK: Measure

    func measureIfNeeded(container: AppContainer) {
        if !didMeasure || measuredContainerPath != container.path {
            measure(container: container)
        }
    }

    func measure(container: AppContainer) {
        guard !isMeasuring, !isCleaning else { return }
        isMeasuring = true
        didMeasure = false
        statusMessage = nil
        print("[CacheCleaner] measuring \(container.bundleID) (\(container.path))")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let handle = consumeExtension(container.path)
            print("[CacheCleaner] grant for \(container.path) -> \(handle)")
            var measured: [CacheLocation: CacheFolderStat] = [:]
            if handle > 0 {
                for location in CacheLocation.allCases {
                    measured[location] = Self.measureFolder(
                        atPath: self.folderPath(container: container, location: location)
                    )
                }
                releaseExtension(handle)
            }
            DispatchQueue.main.async {
                self.isMeasuring = false
                if handle > 0 {
                    self.stats = measured
                    self.didMeasure = true
                    self.measuredContainerPath = container.path
                    for location in CacheLocation.allCases {
                        let stat = measured[location] ?? CacheFolderStat()
                        print("[CacheCleaner] \(container.bundleID) \(location.displayName): exists=\(stat.exists), \(stat.fileCount) file(s), \(stat.size) byte(s)")
                    }
                } else {
                    self.statusMessage = "The sandbox extension for this container was refused (grant \(handle)), so its cache could not be measured."
                }
            }
        }
    }

    /// Walk one folder and total its regular files. Runs under
    /// the caller's grant.
    private static func measureFolder(atPath path: String) -> CacheFolderStat {
        let files = FileManager.default
        var isDirectory: ObjCBool = false
        guard files.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return CacheFolderStat(exists: false)
        }
        var stat = CacheFolderStat(exists: true)
        guard let enumerator = files.enumerator(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return stat
        }
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            stat.fileCount += 1
            stat.size += Int64(values.fileSize ?? 0)
        }
        return stat
    }

    /// Clear one cache entry, truncate-first (see the header
    /// comment for why unlink alone is not the primitive).
    /// Regular files are truncated to zero bytes in place and
    /// then unlinked best-effort; directories are walked
    /// bottom-up and then unlinked best-effort; symlinks are
    /// unlinked without ever following them. Returns whether
    /// the entry is gone, its bytes are freed but a husk
    /// remains, or bytes remain.
    private static func clearEntry(atPath path: String) -> CacheClearOutcome {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            print("[CacheCleaner] could not stat \(path) (errno \(errno))")
            return .failed
        }
        let mode = info.st_mode & S_IFMT
        if mode == S_IFLNK {
            // Never follow a symlink out of the cache folder.
            return removeEntry(atPath: path)
        }
        if mode == S_IFDIR {
            let children = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
            var anyFailed = false
            for child in children {
                if clearEntry(atPath: (path as NSString).appendingPathComponent(child)) == .failed {
                    anyFailed = true
                }
            }
            // A failed child means bytes remain inside.
            if anyFailed { return .failed }
            do {
                try FileManager.default.removeItem(atPath: path)
                return .removed
            } catch {
                print("[CacheCleaner] could not remove directory \(path): \(error.localizedDescription) (code \((error as NSError).code))")
                return .emptied
            }
        }
        if mode == S_IFREG {
            let truncated = truncateFile(atPath: path)
            do {
                try FileManager.default.removeItem(atPath: path)
                return .removed
            } catch {
                if truncated {
                    print("[CacheCleaner] emptied but could not remove \(path): \(error.localizedDescription) (code \((error as NSError).code))")
                    return .emptied
                }
                print("[CacheCleaner] could not remove \(path): \(error.localizedDescription) (code \((error as NSError).code))")
                return .failed
            }
        }
        // Anything else (socket, fifo, device): only unlink applies.
        return removeEntry(atPath: path)
    }

    /// Best-effort unlink of one entry; .removed when it is gone.
    private static func removeEntry(atPath path: String) -> CacheClearOutcome {
        do {
            try FileManager.default.removeItem(atPath: path)
            return .removed
        } catch {
            print("[CacheCleaner] could not remove \(path): \(error.localizedDescription) (code \((error as NSError).code))")
            return .failed
        }
    }

    /// Truncate a regular file to zero bytes in place — the
    /// same open + truncate primitive App Data and Deploy use
    /// to write under a container grant. True when the file is
    /// 0 bytes afterwards.
    private static func truncateFile(atPath path: String) -> Bool {
        guard let handle = FileHandle(forWritingAtPath: path) else {
            print("[CacheCleaner] could not open for truncation \(path) (errno \(errno))")
            return false
        }
        do {
            try handle.truncate(atOffset: 0)
            try handle.synchronize()
            try handle.close()
        } catch {
            print("[CacheCleaner] could not truncate \(path): \(error.localizedDescription) (code \((error as NSError).code))")
            try? handle.close()
            return false
        }
        return true
    }

    // MARK: Clean

    /// Empty the given cache locations of one container: the
    /// folders stay, their contents go. Files that refuse
    /// removal are counted and logged, never hidden.
    func clean(container: AppContainer, locations: [CacheLocation]) {
        guard !isCleaning, !isMeasuring, !locations.isEmpty else { return }
        isCleaning = true
        lastResult = nil
        statusMessage = nil
        print("[CacheCleaner] cleaning \(container.bundleID): \(locations.map { $0.displayName }.joined(separator: ", "))")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let handle = consumeExtension(container.path)
            print("[CacheCleaner] grant for \(container.path) -> \(handle)")
            var result = CacheCleanResult()
            var after: [CacheLocation: CacheFolderStat] = [:]
            if handle > 0 {
                let files = FileManager.default
                for location in locations {
                    let path = self.folderPath(container: container, location: location)
                    guard self.isSafeCachePath(path, container: container) else {
                        print("[CacheCleaner] REFUSED unsafe path: \(path)")
                        result.failedCount += 1
                        continue
                    }
                    let before = Self.measureFolder(atPath: path)
                    guard before.exists else {
                        print("[CacheCleaner] \(location.displayName) does not exist in \(container.bundleID) — skipped")
                        after[location] = before
                        continue
                    }
                    let entries = (try? files.contentsOfDirectory(atPath: path)) ?? []
                    for entry in entries {
                        let entryPath = (path as NSString).appendingPathComponent(entry)
                        switch Self.clearEntry(atPath: entryPath) {
                        case .removed:
                            result.removedCount += 1
                        case .emptied:
                            result.emptiedCount += 1
                        case .failed:
                            result.failedCount += 1
                        }
                    }
                    let measuredAfter = Self.measureFolder(atPath: path)
                    after[location] = measuredAfter
                    let freed = max(Int64(0), before.size - measuredAfter.size)
                    result.freedBytes += freed
                    print("[CacheCleaner] \(container.bundleID) \(location.displayName): freed \(freed) byte(s), removed \(result.removedCount), emptied \(result.emptiedCount), \(result.failedCount) failure(s) so far")
                }
                releaseExtension(handle)
            }
            DispatchQueue.main.async {
                self.isCleaning = false
                if handle > 0 {
                    self.lastResult = result
                    for (location, stat) in after {
                        self.stats[location] = stat
                    }
                    print("[CacheCleaner] done \(container.bundleID): freed \(result.freedBytes) byte(s), removed \(result.removedCount), emptied \(result.emptiedCount), failed \(result.failedCount)")
                } else {
                    self.statusMessage = "The sandbox extension for this container was refused (grant \(handle)), so nothing was cleaned."
                }
            }
        }
    }

    /// Total size across the measured locations.
    func totalSize(locations: [CacheLocation]) -> Int64 {
        locations.reduce(Int64(0)) { $0 + (stats[$1]?.size ?? 0) }
    }
}
