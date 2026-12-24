import Foundation

/// Runs a command line tool off the main thread, streams its stdout lines,
/// and keeps the end of its stderr for error messages. Cancelling the
/// calling task stops the process.
nonisolated enum ProcessRunner {
    struct Result: Sendable {
        var status: Int32
        /// The last lines the tool wrote to stderr.
        var errorTail: String
    }

    /// The app's environment without the debugging switches Xcode adds when it
    /// runs the app: Metal API validation (MTL_DEBUG_LAYER) aborts PyTorch's GPU
    /// kernels, and the injected libraries slow every tool down.
    nonisolated static var inherited: [String: String] {
        let debugging = ["MTL_", "METAL_", "DYLD_", "__XPC_DYLD_", "__XCODE_", "MallocStackLogging", "NSZombieEnabled", "OS_ACTIVITY_DT_MODE"]
        return ProcessInfo.processInfo.environment.filter { key, _ in
            !debugging.contains { key.hasPrefix($0) }
        }
    }

    /// Processes still running, stopped when the app quits.
    private static let running = Running()

    @concurrent
    static func run(
        _ executable: URL,
        _ arguments: [String],
        input: Data? = nil,
        environment: [String: String] = [:],
        lines: AsyncStream<String>.Continuation? = nil
    ) async throws -> Result {
        defer { lines?.finish() }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = inherited.merging(environment) { $1 }
        let stdout = Pipe()
        let stderr = Pipe()
        let stdin = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = input == nil ? FileHandle.nullDevice : stdin

        let box = ProcessBox(process)
        let exitCode = ExitWaiter()
        process.terminationHandler = { proc in
            exitCode.finish(proc.terminationStatus)
        }
        try process.run()
        running.insert(box)
        defer { running.remove(box) }

        // Write stdin asynchronously so payloads > 64 KB cannot deadlock before stdout is read.
        let stdinTask: Task<Void, Never>? = input.map { data in
            Task.detached {
                do {
                    try stdin.fileHandleForWriting.write(contentsOf: data)
                } catch {
                    // Child may have exited early (EPIPE); exit status and stderr will report it.
                }
                try? stdin.fileHandleForWriting.close()
            }
        }

        // Drain stderr asynchronously so we never lose buffered tail bytes on exit.
        let stderrTask = Task.detached { () -> String in
            var data = Data()
            do {
                for try await byte in stderr.fileHandleForReading.bytes {
                    data.append(byte)
                    if data.count > 8_192 { data = Data(data.suffix(4_096)) }
                }
            } catch {
            }
            let tail = data.count > 4_096 ? Data(data.suffix(4_096)) : data
            return String(decoding: tail, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return try await withTaskCancellationHandler {
            do {
                for try await line in stdout.fileHandleForReading.bytes.lines {
                    lines?.yield(line)
                }
            } catch {
                box.terminate()
                stdinTask?.cancel()
                _ = await exitCode.wait()
                _ = await stderrTask.value
                throw error
            }
            let status = await exitCode.wait()
            await stdinTask?.value
            let errorTail = await stderrTask.value
            try Task.checkCancellation()
            return Result(status: status, errorTail: errorTail)
        } onCancel: {
            box.terminate()
        }
    }

    /// Stops every running tool. Called when the app quits.
    static func terminateAll() {
        running.terminateAll()
    }

    private final class ExitWaiter: @unchecked Sendable {
        private let lock = NSLock()
        private var status: Int32?
        private var continuation: CheckedContinuation<Int32, Never>?

        func finish(_ code: Int32) {
            let cont: CheckedContinuation<Int32, Never>? = lock.withLock {
                status = code
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(returning: code)
        }

        func wait() async -> Int32 {
            await withCheckedContinuation { cont in
                let existing: Int32? = lock.withLock {
                    if let status { return status }
                    continuation = cont
                    return nil
                }
                if let existing { cont.resume(returning: existing) }
            }
        }
    }

    private final class ProcessBox: @unchecked Sendable, Hashable {
        let process: Process
        init(_ process: Process) { self.process = process }
        func terminate() {
            guard process.isRunning else { return }
            let pid = process.processIdentifier
            process.terminate()
            // Escalate to SIGKILL if the worker ignores SIGTERM (e.g., stuck in a GPU kernel).
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { [process] in
                if process.isRunning, pid > 0 {
                    kill(pid, SIGKILL)
                }
            }
        }
        static func == (a: ProcessBox, b: ProcessBox) -> Bool { a === b }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
    }

    private final class Running: @unchecked Sendable {
        private let lock = NSLock()
        private var boxes: Set<ProcessBox> = []
        func insert(_ box: ProcessBox) { lock.withLock { _ = boxes.insert(box) } }
        func remove(_ box: ProcessBox) { lock.withLock { _ = boxes.remove(box) } }
        func terminateAll() { lock.withLock { boxes }.forEach { $0.terminate() } }
    }
}
