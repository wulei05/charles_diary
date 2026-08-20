import Foundation

/// Result of running a configured CLI data-source command.
public struct CLIResult: Equatable {
    public var output: String     // combined stdout+stderr, trimmed and truncated
    public var exitCode: Int32?   // nil if it timed out or failed to launch
    public var timedOut: Bool
    public init(output: String, exitCode: Int32?, timedOut: Bool) {
        self.output = output; self.exitCode = exitCode; self.timedOut = timedOut
    }
}

/// Runs a shell command through a login shell, capturing combined output with a
/// hard timeout and a byte cap. Used to pull extra context (e.g. `git log`) into
/// the daily reports. Blocking — call it off the main thread.
public enum CLIRunner {
    public static func run(command: String,
                           timeout: TimeInterval = 10,
                           maxBytes: Int = 4000,
                           shell: String = "/bin/zsh") -> CLIResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-lc", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            return CLIResult(output: "failed to launch: \(error.localizedDescription)",
                             exitCode: nil, timedOut: false)
        }

        // Drain the pipe concurrently so a large output can't deadlock the child
        // by filling the pipe buffer while we wait for it to exit.
        let handle = pipe.fileHandleForReading
        let group = DispatchGroup()
        group.enter()
        var collected = Data()
        DispatchQueue.global(qos: .utility).async {
            collected = handle.readDataToEndOfFile()
            group.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        while process.isRunning {
            if Date() >= deadline {
                process.terminate()
                timedOut = true
                break
            }
            usleep(50_000) // 50ms
        }
        process.waitUntilExit()
        group.wait() // readDataToEndOfFile returns once the pipe closes (child gone)

        var out = String(data: collected, encoding: .utf8) ?? ""
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.utf8.count > maxBytes {
            let clipped = Array(out.utf8.prefix(maxBytes))
            out = String(decoding: clipped, as: UTF8.self) + "\n…(truncated)"
        }
        return CLIResult(output: out,
                         exitCode: timedOut ? nil : process.terminationStatus,
                         timedOut: timedOut)
    }
}
