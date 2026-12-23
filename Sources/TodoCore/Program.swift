import Foundation

/// Runs a command-line program and returns what it printed.
enum Program {
    struct TimedOut: Error {}

    static func run(_ executable: URL, _ arguments: [String], in folder: URL, environment: [String: String],
                    input: Data = Data(), timeout: TimeInterval) throws -> (status: Int32, output: Data) {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToDo-run-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        // Files rather than pipes: no deadlock on large output and no SIGPIPE if the program exits early.
        let inputFile = scratch.appendingPathComponent("in"), outputFile = scratch.appendingPathComponent("out")
        try input.write(to: inputFile)
        try Data().write(to: outputFile)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = environment
        process.standardInput = try FileHandle(forReadingFrom: inputFile)
        process.standardOutput = try FileHandle(forWritingTo: outputFile)
        process.standardError = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw TimedOut()
        }
        return (process.terminationStatus, try Data(contentsOf: outputFile))
    }

    /// Runs blocking work off the main thread and off Swift's own small thread pool.
    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result { try work() }) }
        }
    }
}
