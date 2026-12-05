import Foundation
import Combine
import Darwin

class Console: ObservableObject {
    @Published var output = ""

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
        guard let url = logFileURL, let data = string.data(using: .utf8) else { return }
        logFileQueue.async {
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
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
    }

    func start() {
        guard !started else { return }
        started = true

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
