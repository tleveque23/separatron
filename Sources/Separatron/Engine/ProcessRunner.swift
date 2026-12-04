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

        let tail = Tail()
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { tail.append(data) }
        }
        let box = ProcessBox(process)
        try process.run()
        running.insert(box)
        defer { running.remove(box) }
        if let input {
            try stdin.fileHandleForWriting.write(contentsOf: input)
            try stdin.fileHandleForWriting.close()
        }
        return try await withTaskCancellationHandler {
            for try await line in stdout.fileHandleForReading.bytes.lines {
                lines?.yield(line)
            }
            box.process.waitUntilExit()
            stderr.fileHandleForReading.readabilityHandler = nil
            try Task.checkCancellation()
            return Result(status: box.process.terminationStatus, errorTail: tail.text)
        } onCancel: {
            box.terminate()
        }
    }

    /// Stops every running tool. Called when the app quits.
    static func terminateAll() {
        running.terminateAll()
    }

    private final class ProcessBox: @unchecked Sendable, Hashable {
        let process: Process
        init(_ process: Process) { self.process = process }
        func terminate() { if process.isRunning { process.terminate() } }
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

    /// The last 4 KB of a stream.
    private final class Tail: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ more: Data) {
            lock.withLock {
                data.append(more)
                if data.count > 4_096 { data = data.suffix(4_096) }
            }
        }
        var text: String {
            lock.withLock { String(decoding: data, as: UTF8.self) }.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
