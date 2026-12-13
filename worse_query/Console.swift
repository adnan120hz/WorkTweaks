import Foundation
import Combine
import Darwin

class Console: ObservableObject {
    @Published var output = ""

    /// The live instance (set in start()), so code without an
    /// environment reference — e.g. the Status Bar auto-respring
    /// path — can force a synchronous log-file flush before the
    /// process dies in the respring.
    private(set) static weak var shared: Console?

    private var pipe: Pipe?
    private var originalOut: Int32 = 0
    private var started = false

    // Performance (fix for app-wide lag): stdout chunks are buffered
    // and flushed to the published string at most ~10x per second, and
    // the stored output is capped. Previously every chunk appended
    // straight to one unbounded String that the Log and Sandbox tabs
    // render as a single Text — as it grew, each new line re-laid out
    // the whole transcript on the main thread, lagging the whole app.
    private var pending = ""
    private var flushScheduled = false
    private let maxCharacters = 60_000

    /// Log file in Documents: the in-memory Log (cap 60,000
    /// chars) is lost on restart — the 2026-12-05 restore
    /// failure could never be diagnosed because its lines
    /// died with the reboot. Every flushed chunk is also
    /// appended here (capped, oldest dropped first), so a
    /// failed backup / restore can still be read after a
    /// restart. File writes never break the app: any error
    /// is swallowed and the in-memory Log keeps working.
    private let logFileQueue = DispatchQueue(label: "cc.forcequit.worse-query.consoleFile")
    private let maxLogFileBytes = 512 * 1024
    private var logFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("WorkTweaks.log")
    }

    private func appendToLogFile(_ string: String) {
        logFileQueue.async { self.writeToLogFile(string, sync: false) }
    }

    private func writeToLogFile(_ string: String, sync: Bool) {
        guard let url = logFileURL, let data = string.data(using: .utf8) else { return }
        do {
                if FileManager.default.fileExists(atPath: url.path) {
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
                    // Before a respring the process is about to
                    // die: fsync so the lines survive on disk
                    // instead of sitting in the page cache.
                    if sync { try handle.synchronize() }
                } else {
                    try data.write(to: url, options: .atomic)
                }
                // Cap: keep the last ~512 KB, cutting at a
                // line boundary. Checked only when the file
                // is well over the cap, so the common path
                // stays a single append.
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                if let size = attrs[.size] as? Int, size > self.maxLogFileBytes + 256 * 1024,
                   let all = try? Data(contentsOf: url), all.count > self.maxLogFileBytes {
                    let tail = all.suffix(self.maxLogFileBytes)
                    if let newline = tail.firstIndex(of: 0x0A) {
                        try? Data(tail[tail.index(after: newline)...]).write(to: url, options: .atomic)
                    }
                }
        } catch {
            // Logging must never break the app.
        }
    }

    /// Drain the in-memory buffer and append it to the log
    /// file synchronously with fsync. Called right before an
    /// auto-respring: the Log tab only shows this process's
    /// in-memory output, so without this the Apply lines died
    /// with the respring and the relaunched app showed only
    /// startup lines (device 2026-12-13, build e9f98082).
    /// Must be called on the main queue (buffer state).
    func flushLogFileSync() {
        if !pending.isEmpty {
            let chunk = pending
            pending = ""
            output += chunk
            logFileQueue.sync { self.writeToLogFile(chunk, sync: true) }
        } else {
            logFileQueue.sync { }
        }
    }

    static func flushLogFileSync() {
        shared?.flushLogFileSync()
    }

    /// Write one line straight to the log file (fsync) as
    /// well as stdout, so a tap is on disk immediately even
    /// if the pipe/buffer path has not delivered yet.
    static func logLineSync(_ line: String) {
        // Direct to file + in-memory output, bypassing the
        // stdout pipe so the line is not written twice when
        // the pipe chunk later flushes.
        guard let console = shared else { print(line); return }
        console.logFileQueue.sync {
            console.writeToLogFile(line + "\n", sync: true)
        }
        if Thread.isMainThread {
            console.output += line + "\n"
        } else {
            DispatchQueue.main.async { console.output += line + "\n" }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        Console.shared = self

        // Restore the tail of the previous session's log file
        // into the Log tab. After a respring the app relaunches
        // with empty in-memory output; the Apply lines that
        // caused the respring lived in the dead process and
        // only existed in this file, invisible to the user.
        if let url = logFileURL,
           let data = try? Data(contentsOf: url), !data.isEmpty {
            let tail = data.suffix(30_000)
            if let text = String(data: Data(tail), encoding: .utf8) {
                output = "--- previous session log (from file) ---\n"
                    + text
                    + "\n--- this session ---\n"
            }
        }

        let newPipe = Pipe()
        pipe = newPipe

        originalOut = dup(STDOUT_FILENO)
        dup2(newPipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        setvbuf(stdout, nil, _IONBF, 0)

        newPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if let self = self {
                data.withUnsafeBytes { rawBuffer in
                    _ = write(self.originalOut, rawBuffer.baseAddress, data.count)
                }
            }
            if let string = String(data: data, encoding: .utf8), !string.isEmpty {
                DispatchQueue.main.async {
                    self?.buffer(string)
                }
            }
        }

        print("WorkTweaks console ready.")
        if let url = logFileURL {
            print("WorkTweaks console log file: \(url.path)")
        }
    }

    private func buffer(_ string: String) {
        pending += string
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            guard !self.pending.isEmpty else { return }
            let chunk = self.pending
            self.output += chunk
            self.pending = ""
            self.appendToLogFile(chunk)
            if self.output.count > self.maxCharacters {
                // Drop the oldest half, cutting at a line boundary.
                let target = self.output.index(self.output.startIndex, offsetBy: self.output.count - self.maxCharacters / 2)
                if let newline = self.output.range(of: "\n", range: target..<self.output.endIndex)?.upperBound {
                    self.output = String(self.output[newline...])
                } else {
                    self.output = String(self.output[target...])
                }
            }
        }
    }
}
