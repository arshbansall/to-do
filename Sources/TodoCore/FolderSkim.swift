import Foundation

/// A quick look at a folder, aimed at codebases: what it is, what's in progress, and which code matches the note.
struct FolderSkim {
    private let root: URL
    private let words: [String]
    private let deadline = Date().addingTimeInterval(6)

    init(_ root: URL, words: [String]) {
        self.root = root
        self.words = words
    }

    func read() throws -> String {
        // Throws when macOS has denied access, which would otherwise look like an empty folder.
        do { _ = try FileManager.default.contentsOfDirectory(atPath: root.path) } catch {
            throw RewriteError("the app isn't allowed to open \(root.lastPathComponent)")
        }
        let tracked = git(["ls-files", "--cached", "--others", "--exclude-standard", "-z"])
        let isRepo = tracked != nil
        let files = (tracked.map { $0.split(separator: "\0").map(String.init) } ?? listFiles()).filter(isUseful)
        let changed = isRepo ? changedFiles() : []

        var parts = ["\(isRepo ? "Codebase" : "Folder"): \(root.lastPathComponent)"]
        func add(_ title: String, _ body: String?) {
            guard let body = body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return }
            parts.append("\(title):\n\(body)")
        }
        // Most useful first, because the whole excerpt has a length limit.
        add("Code that matches words in the note", matches(files, changed: changed))
        if isRepo {
            add("Current branch", git(["branch", "--show-current"]))
            add("Changed but not committed", changed.prefix(20).joined(separator: "\n"))
            add("Latest commits", git(["log", "-10", "--no-show-signature", "--format=%ad %s", "--date=short", "--", "."]))
        }
        add("Project file", firstFile(["package.json", "pyproject.toml", "Cargo.toml", "go.mod", "Package.swift", "Gemfile",
                                       "pom.xml", "build.gradle", "composer.json", "requirements.txt"], in: files, limit: 1_200))
        add("README", firstFile(["readme.md", "readme", "readme.txt", "readme.rst", "readme.mdx"], in: files, limit: 2_500))
        add("Layout", layout(files))
        return parts.joined(separator: "\n\n")
    }

    // MARK: Finding the code the note is about

    private func matches(_ files: [String], changed: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        let changedSet = Set(changed)
        func pathHits(_ file: String) -> Set<Int> {
            let lower = file.lowercased()
            return Set(words.indices.filter { lower.contains(words[$0]) })
        }
        // In a huge codebase, read the likeliest files first and stop at the limit.
        let order = files.map { (file: $0, hits: pathHits($0)) }
            .sorted { ($0.hits.count + (changedSet.contains($0.file) ? 1 : 0)) > ($1.hits.count + (changedSet.contains($1.file) ? 1 : 0)) }

        var found: [(file: String, path: Set<Int>, body: Set<Int>)] = []
        var filesWithWord = [Int](repeating: 0, count: words.count)
        for entry in order.prefix(4_000) {
            if Date() > deadline { break }
            var body = Set<Int>()
            if let text = text(entry.file, maxBytes: 200_000)?.lowercased() {
                body = Set(words.indices.filter { text.contains(words[$0]) })
            }
            guard !body.isEmpty || !entry.hits.isEmpty else { continue }
            for word in body.union(entry.hits) { filesWithWord[word] += 1 }
            found.append((entry.file, entry.hits, body))
        }
        // A word found in few files says more than one found everywhere. A match in the path counts most.
        func score(_ entry: (file: String, path: Set<Int>, body: Set<Int>)) -> Double {
            func weight(_ word: Int) -> Double { 1 / Double(filesWithWord[word]).squareRoot() }
            let isDoc = ["md", "mdx", "txt", "rst"].contains((entry.file as NSString).pathExtension.lowercased())
            return (entry.path.reduce(0) { $0 + 3 * weight($1) } + entry.body.reduce(0) { $0 + weight($1) })
                * (changedSet.contains(entry.file) ? 1.3 : 1) * (isDoc ? 0.5 : 1)
        }
        let best = found.map { ($0.file, score($0)) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(6)
        return best.map { file, _ in
            let lines = text(file, maxBytes: 200_000).map { Skimmer.matchingLines(in: $0, words: words, max: 8) } ?? []
            return ([file] + lines.map { "  " + $0 }).joined(separator: "\n")
        }.joined(separator: "\n")
    }

    // MARK: Listing and reading

    private static let skippedFolders: Set<String> = [
        "node_modules", "build", "dist", "out", "target", "vendor", "Pods", "DerivedData", "venv", "__pycache__", "coverage",
    ]
    private static let skippedNames: Set<String> = [
        "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "Cargo.lock", "poetry.lock", "uv.lock",
        "Gemfile.lock", "composer.lock", "Package.resolved", "go.sum",
    ]

    private func isUseful(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent
        return !Secrets.isPrivate(name) && !Self.skippedNames.contains(name)
            && !name.hasSuffix(".min.js") && !name.hasSuffix(".min.css") && !name.hasSuffix(".map")
            && !path.split(separator: "/").dropLast().contains { Self.skippedFolders.contains(String($0)) }
    }

    private func listFiles() -> [String] {
        guard let walk = FileManager.default.enumerator(at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: [.isRegularFileKey],
                                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [String] = []
        for case let url as URL in walk {
            if files.count >= 5_000 || Date() > deadline { break }
            if Self.skippedFolders.contains(url.lastPathComponent) || walk.level > 8 { walk.skipDescendants(); continue }
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                files.append(url.pathComponents.suffix(walk.level).joined(separator: "/"))
            }
        }
        return files
    }

    /// Never follows a link out of the folder.
    private func text(_ file: String, maxBytes: Int) -> String? {
        let url = root.appendingPathComponent(file).resolvingSymlinksInPath()
        guard url.path.hasPrefix(root.resolvingSymlinksInPath().path + "/"), !Secrets.isPrivate(url.lastPathComponent),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return nil }
        return Skimmer.plainText(url, maxBytes: maxBytes)
    }

    private func firstFile(_ names: [String], in files: [String], limit: Int) -> String? {
        for name in names {
            if let file = files.first(where: { $0.lowercased() == name.lowercased() }), let text = text(file, maxBytes: 20_000) {
                return "(\(file))\n" + text.prefix(limit)
            }
        }
        return nil
    }

    private func layout(_ files: [String]) -> String {
        var counts: [String: Int] = [:]
        for file in files {
            let parts = file.split(separator: "/")
            counts[parts.count == 1 ? file : parts.prefix(min(2, parts.count - 1)).joined(separator: "/") + "/", default: 0] += 1
        }
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(40).sorted { $0.key < $1.key }
            .map { $0.key.hasSuffix("/") ? "\($0.key) (\($0.value) files)" : $0.key }.joined(separator: "\n")
    }

    // MARK: Git

    private func changedFiles() -> [String] {
        // --relative keeps paths matching ls-files when the attached folder is inside a larger repository.
        let edited = git(["diff", "HEAD", "--name-only", "--relative", "--no-ext-diff", "-z"]) ?? ""
        let added = git(["ls-files", "--others", "--exclude-standard", "-z"]) ?? ""
        return (edited + added).split(separator: "\0").map(String.init).filter(isUseful)
    }

    /// Nil when the folder isn't in a Git repository. Reads only: optional locks and repository hooks are off.
    private func git(_ arguments: [String]) -> String? {
        let environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "GIT_OPTIONAL_LOCKS": "0",
                           "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "en_US.UTF-8"]
        guard let result = try? Program.run(URL(fileURLWithPath: "/usr/bin/git"),
                                            ["-c", "core.fsmonitor=false", "-c", "core.quotepath=false", "--no-pager"] + arguments,
                                            in: root, environment: environment, timeout: 5),
              result.status == 0 else { return nil }
        return String(decoding: result.output, as: UTF8.self)
    }
}
