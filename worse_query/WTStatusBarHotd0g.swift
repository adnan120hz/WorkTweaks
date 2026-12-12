import Foundation

// MARK: - Status Bar silent icon via hotd0g (flag-gated)
//
// Prepared 2026-12-13 at the user's order ("dia bisa status bar
// tambahin ya"). The silent-icon change itself is the same one
// the guide-only SilentIconGuideCard teaches by hand: in the
// MobileGestalt cache plist, CacheData serializes as 51-byte
// base64 lines starting at file line 7, and the guide's line
// 101 (chunk 94) has one letter changed E -> A, then Apply +
// restart. There is no CacheExtra key for it.
//
// What hotd0g adds is the WRITE PATH, not a new tweak: the
// existing engine reaches that plist through the worse_query
// sandbox extension (GestaltManager.grantMGAccess), which is
// patched on iOS 27.3 beta 2+. hotd0g (Simon Münch / lostfnm,
// GPL-3.0) claims iOS 15.0-27.3 RC and its fid route grants
// un-stat-able paths like the SystemGroup gestalt directory,
// so this file applies the same line-101 edit through
// WTHotd0g instead. Everything here is behind
// wt.hotd0gEnabled (default OFF): with the flag off the
// separate Status Bar menu (Sandbox, not Tweaks) only
// explains the feature and nothing here is called. The
// guide-only silent icon card in Tweaks stays manual.
//
// Honesty rules, same as the Siri patch:
//  * The exact byte behind "E -> A" is not documented in the
//    repo, so this does NOT guess an offset. It renders chunk
//    94 as the base64 line the guide names and flips E -> A
//    only when that line contains exactly one "E". Zero or
//    several "E"s refuse with an honest error (edit by hand).
//  * Write capability is unproven on device (shim proves
//    token class + W_OK, never writes). Apply therefore
//    requires tokenClass == "read-write" and writable, backs
//    up the original file bytes before writing, verifies by
//    re-reading, and rolls back on any mismatch.
//  * Revert restores only the chunk-94 bytes from that
//    backup, so tweaks applied since are not undone.

enum WTStatusBarHotd0g {
    /// CacheData bytes per base64 line (same as Siri patch).
    static let lineLength = 51
    /// Guide line 101; CacheData starts at file line 7.
    static let guideChunk = 94

    private static var backupURL: URL {
        MGPaths.backupsDir.appendingPathComponent("hotd0g-silent-icon-original.plist")
    }

    enum State {
        case off          // line 101 has exactly one E — applicable
        case on           // chunk matches the flipped backup chunk
        case unknown(String)
    }

    struct Result {
        let ok: Bool
        let message: String
    }

    // MARK: Chunk helpers

    private static func chunk(in cacheData: Data) -> Data? {
        let start = guideChunk * lineLength
        guard start + lineLength <= cacheData.count else { return nil }
        return Data(cacheData[start..<(start + lineLength)])
    }

    /// The base64 line exactly as the plist serializer wraps it.
    private static func base64Line(_ chunk: Data) -> String {
        chunk.base64EncodedString()
    }

    /// Flips the single E to A in the line, or nil if the line
    /// does not contain exactly one E. Returns the new chunk.
    private static func flippedChunk(_ chunk: Data) -> Data? {
        let line = base64Line(chunk)
        guard line.filter({ $0 == "E" }).count == 1 else { return nil }
        let flipped = line.replacingOccurrences(of: "E", with: "A")
        guard let data = Data(base64Encoded: flipped), data.count == lineLength else { return nil }
        return data
    }

    private static func state(cacheData: Data) -> State {
        guard let chunk = chunk(in: cacheData) else {
            return .unknown("CacheData is too short for line 101.")
        }
        if flippedChunk(chunk) != nil { return .off }
        // Already flipped? Compare against the backup's chunk
        // flipped the same way — the only trustworthy reference.
        if let backup = try? Data(contentsOf: backupURL),
           let backupDict = try? PropertyListSerialization.propertyList(
               from: backup, options: [], format: nil) as? [String: Any],
           let backupCache = backupDict["CacheData"] as? Data,
           let backupChunk = self.chunk(in: backupCache),
           let expected = flippedChunk(backupChunk),
           expected == chunk {
            return .on
        }
        let eCount = base64Line(chunk).filter { $0 == "E" }.count
        return .unknown("Line 101 has \(eCount) \"E\" letters, not exactly one — refusing to guess. Edit it by hand with the guide below.")
    }

    // MARK: Grant + load

    private struct Loaded {
        let fileData: Data
        let dict: NSMutableDictionary
        let cacheData: NSMutableData
    }

    /// Grants the gestalt directory via hotd0g (fid route
    /// first — the SystemGroup path is not stat-able from the
    /// sandbox — then the plain path grant) and loads the
    /// plist. Every stage logs; failures say which stage.
    private static func grantAndLoad() -> (Loaded?, String?) {
        print("[hotd0g-statusbar] stage: connect")
        guard WTHotd0g.connect() else {
            return (nil, "hotd0g could not connect to VoiceShortcuts.xpc.")
        }
        print("[hotd0g-statusbar] stage: grant fid \(MGPaths.gestaltDir)")
        var grant = WTHotd0g.grantViaFid(path: MGPaths.gestaltDir)
        print("[hotd0g-statusbar] fid grant ok=\(grant.ok) class=\(grant.tokenClass) writable=\(grant.writable) stage=\(grant.stage) \(grant.detail)")
        if !grant.ok {
            print("[hotd0g-statusbar] stage: grant path fallback")
            grant = WTHotd0g.grant(path: MGPaths.gestaltDir)
            print("[hotd0g-statusbar] path grant ok=\(grant.ok) class=\(grant.tokenClass) writable=\(grant.writable) stage=\(grant.stage) \(grant.detail)")
        }
        guard grant.ok else {
            return (nil, "hotd0g grant failed (\(grant.stage)): \(grant.detail)")
        }
        guard grant.tokenClass == "read-write", grant.writable else {
            return (nil, "hotd0g token is not read-write (class \(grant.tokenClass), writable \(grant.writable)) — refusing to write.")
        }
        print("[hotd0g-statusbar] stage: read \(MGPaths.gestalt)")
        guard let fileData = try? Data(contentsOf: URL(fileURLWithPath: MGPaths.gestalt)) else {
            return (nil, "Could not read MobileGestalt.plist after the hotd0g grant.")
        }
        guard let dict = try? NSMutableDictionary(contentsOf: URL(fileURLWithPath: MGPaths.gestalt), error: ()),
              let cacheData = dict["CacheData"] as? NSMutableData else {
            return (nil, "MobileGestalt.plist is invalid or CacheData is missing.")
        }
        return (Loaded(fileData: fileData, dict: dict, cacheData: cacheData), nil)
    }

    // MARK: Public API (flag-gated, background-safe)

    /// Current silent-icon state. Flag off = unknown/disabled,
    /// and no hotd0g call is made.
    static func currentState(completion: @escaping (State) -> Void) {
        guard WTHotd0g.isEnabled else {
            completion(.unknown("hotd0g is off."))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let (loaded, error) = grantAndLoad()
            let result: State
            if let loaded {
                result = state(cacheData: loaded.cacheData as Data)
            } else {
                result = .unknown(error ?? "hotd0g load failed.")
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Applies (enabled=true) or reverts (false) the silent
    /// icon through hotd0g. Backup first, verify after,
    /// rollback on mismatch. Restart still required, exactly
    /// like the manual guide.
    static func set(enabled: Bool, completion: @escaping (Result) -> Void) {
        guard WTHotd0g.isEnabled else {
            completion(Result(ok: false, message: "hotd0g is off."))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = setSync(enabled: enabled)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func setSync(enabled: Bool) -> Result {
        let (loaded, error) = grantAndLoad()
        guard let loaded else {
            return Result(ok: false, message: error ?? "hotd0g load failed.")
        }
        guard let currentChunk = chunk(in: loaded.cacheData as Data) else {
            return Result(ok: false, message: "CacheData is too short for line 101.")
        }

        let newChunk: Data
        if enabled {
            guard let flipped = flippedChunk(currentChunk) else {
                if case .on = state(cacheData: loaded.cacheData as Data) {
                    return Result(ok: true, message: "Silent icon is already on.")
                }
                let eCount = base64Line(currentChunk).filter { $0 == "E" }.count
                return Result(ok: false, message: "Line 101 has \(eCount) \"E\" letters, not exactly one — refusing to guess. Edit it by hand with the guide below.")
            }
            newChunk = flipped
        } else {
            // Revert = original chunk bytes from the backup.
            guard let backup = try? Data(contentsOf: backupURL),
                  let backupDict = try? PropertyListSerialization.propertyList(
                      from: backup, options: [], format: nil) as? [String: Any],
                  let backupCache = backupDict["CacheData"] as? Data,
                  let backupChunk = self.chunk(in: backupCache) else {
                return Result(ok: false, message: "No hotd0g silent-icon backup found — nothing to revert to.")
            }
            if backupChunk == currentChunk {
                return Result(ok: true, message: "Silent icon is already off.")
            }
            newChunk = backupChunk
        }

        // Backup the pristine file before the first write.
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            print("[hotd0g-statusbar] stage: backup -> \(backupURL.path)")
            do {
                try loaded.fileData.write(to: backupURL, options: [.withoutOverwriting])
            } catch {
                return Result(ok: false, message: "Backup failed: \(error.localizedDescription)")
            }
        }

        // Patch only chunk 94, serialize like the engine does.
        let start = guideChunk * lineLength
        loaded.cacheData.replaceBytes(in: NSRange(location: start, length: lineLength),
                                      withBytes: (newChunk as NSData).bytes)
        let outData: Data
        do {
            outData = try PropertyListSerialization.data(
                fromPropertyList: loaded.dict, format: .xml, options: 0)
        } catch {
            return Result(ok: false, message: "Could not serialize MobileGestalt.plist: \(error.localizedDescription)")
        }

        print("[hotd0g-statusbar] stage: write \(MGPaths.gestalt)")
        guard WTHotd0g.write(data: outData, to: MGPaths.gestalt) else {
            return Result(ok: false, message: "hotd0g write failed — see Log.")
        }

        // Verify by re-reading; rollback to the pre-write bytes
        // on any mismatch.
        print("[hotd0g-statusbar] stage: verify")
        let verified: Bool = {
            guard let reread = try? Data(contentsOf: URL(fileURLWithPath: MGPaths.gestalt)),
                  let dict = try? PropertyListSerialization.propertyList(
                      from: reread, options: [], format: nil) as? [String: Any],
                  let cache = dict["CacheData"] as? Data,
                  let rereadChunk = chunk(in: cache) else { return false }
            return rereadChunk == newChunk
        }()
        guard verified else {
            print("[hotd0g-statusbar] verify FAILED — rolling back")
            _ = WTHotd0g.write(data: loaded.fileData, to: MGPaths.gestalt)
            return Result(ok: false, message: "Write did not verify — original file restored. See Log.")
        }

        print("[hotd0g-statusbar] done enabled=\(enabled)")
        return Result(ok: true, message: enabled
            ? "Silent icon applied via hotd0g. Restart your iPhone to see it."
            : "Silent icon removed via hotd0g. Restart your iPhone to see it.")
    }
}
