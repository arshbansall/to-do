import Foundation

/// Rewrites tasks by running the installed Claude Code program with the user's own login.
public struct ClaudeCLI: Rewriter {
    public static let model = "claude-haiku-5-5"

    let executable: URL
    let timeout: TimeInterval

    public init(executable: URL, timeout: TimeInterval = 60) {
        self.executable = executable
        self.timeout = timeout
    }

    /// Apps don't get the shell's PATH, so look in the usual install locations.
    public static func locate(custom: String = "", home: String = NSHomeDirectory()) -> URL? {
        let custom = (custom.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        let candidates = custom.isEmpty ? [
            "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude", "\(home)/.claude/local/claude",
        ] : [custom]
        return candidates.first { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
                && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
        }.map { URL(fileURLWithPath: $0) }
    }

    public func rewrite(_ request: RewriteRequest) async throws -> Rewrite {
        let input = Data(RewritePrompt.user(request).utf8)
        let output = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try run(input: input) })
            }
        }
        return try Self.parse(output)
    }

    private func run(input: Data) throws -> Data {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToDo-claude-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Files rather than pipes: no deadlock on large output and no SIGPIPE if claude exits early.
        let inputFile = folder.appendingPathComponent("in"), outputFile = folder.appendingPathComponent("out")
        let work = folder.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try input.write(to: inputFile)
        try Data().write(to: outputFile)

        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = work
        process.arguments = [
            "-p", "--model", Self.model, "--output-format", "json",
            "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence",
            "--system-prompt", RewritePrompt.system, "--json-schema", RewritePrompt.schema,
        ]
        // A minimal environment keeps API keys out, so usage stays on the Claude login.
        process.environment = [
            "HOME": NSHomeDirectory(), "USER": NSUserName(),
            "PATH": "\(executable.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        process.standardInput = try FileHandle(forReadingFrom: inputFile)
        process.standardOutput = try FileHandle(forWritingTo: outputFile)
        process.standardError = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { throw RewriteError("Couldn't start Claude Code. Check its location in Settings.") }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw RewriteError("Claude took too long. Check your connection and try again.")
        }
        return try Data(contentsOf: outputFile)
    }

    static func parse(_ data: Data) throws -> Rewrite {
        struct Output: Decodable {
            struct Task: Decodable { let title, details, question, group: String }
            let isError: Bool
            let result: String?
            let structuredOutput: Task?
            enum CodingKeys: String, CodingKey {
                case result, isError = "is_error", structuredOutput = "structured_output"
            }
        }
        guard let output = try? JSONDecoder().decode(Output.self, from: data) else {
            throw RewriteError("Claude's reply couldn't be read. Try again.")
        }
        if output.isError {
            let reason = output.result ?? ""
            if reason.localizedCaseInsensitiveContains("login") || reason.localizedCaseInsensitiveContains("authenticat") {
                throw RewriteError("Claude isn't signed in. Open Terminal, run claude, and type /login.")
            }
            throw RewriteError(reason.isEmpty ? "Claude couldn't rewrite this. Try again." : String(reason.prefix(200)))
        }
        guard let task = output.structuredOutput else {
            throw RewriteError("Claude couldn't rewrite this. Try again.")
        }
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !clean(task.title).isEmpty else { throw RewriteError("Claude returned an empty title. Try again.") }
        return Rewrite(title: clean(task.title), details: clean(task.details),
                       question: clean(task.question), quadrant: Quadrant(key: task.group))
    }
}
