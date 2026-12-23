import AppKit
import Foundation
import PDFKit

/// Takes a quick look at a task's attachment and returns a short excerpt for Claude.
/// The app reads; Claude only ever sees this excerpt.
public enum Skimmer {
    static let limit = 14_000

    public static func skim(_ request: RewriteRequest) async throws -> String? {
        guard let attachment = Attachment(stored: request.attachment) else { return nil }
        let words = keywords(in: [request.originalText, request.title, request.details, request.answers].joined(separator: " "))
        let text: String
        switch attachment {
        case .link(let url): text = try await WebSkim.read(url)
        case .path(let url):
            let isFolder = attachment.isFolder
            text = try await Program.inBackground {
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw RewriteError("\(url.lastPathComponent) isn't there any more")
                }
                return isFolder ? try FolderSkim(url, words: words).read() : file(url, words: words)
            }
        }
        return String(Secrets.redact(text).prefix(limit))
    }

    // MARK: Files

    static func file(_ url: URL, words: [String]) -> String {
        var parts = ["File: \(url.lastPathComponent)", "In folder: \(url.deletingLastPathComponent().lastPathComponent)"]
        if Secrets.isPrivate(url.lastPathComponent) {
            parts.append("(Contents not read: this kind of file usually holds passwords or keys.)")
        } else if let text = document(url) ?? plainText(url, maxBytes: 2_000_000) {
            parts.append("Start of the file:\n" + String(text.prefix(5_000)))
            let lines = matchingLines(in: text, words: words, max: 25)
            if text.count > 5_000, !lines.isEmpty {
                parts.append("Lines that match the note:\n" + lines.joined(separator: "\n"))
            }
        }
        return parts.joined(separator: "\n\n")
    }

    private static func document(_ url: URL) -> String? {
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let pdf = PDFDocument(url: url) else { return nil }
            return (0..<min(3, pdf.pageCount)).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        case "docx", "doc", "rtf", "odt":
            return try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string
        default: return nil
        }
    }

    /// Nil for anything that isn't readable text.
    static func plainText(_ url: URL, maxBytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes), !data.prefix(8_000).contains(0) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func matchingLines(in text: String, words: [String], max: Int) -> [String] {
        guard !words.isEmpty else { return [] }
        var found: [(number: Int, hits: Int, text: String)] = []
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let lower = line.lowercased()
            let hits = words.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
            if hits > 0 { found.append((index + 1, hits, String(line.trimmingCharacters(in: .whitespaces).prefix(160)))) }
        }
        return found.sorted { ($1.hits, $0.number) < ($0.hits, $1.number) }.prefix(max)
            .sorted { $0.number < $1.number }.map { "\($0.number): \($0.text)" }
    }

    // MARK: Words from the note

    private static let ignored: Set<String> = [
        "the", "and", "for", "with", "that", "this", "from", "into", "not", "but", "are", "was", "has", "have", "can", "you",
        "your", "its", "all", "any", "out", "off", "too", "some", "when", "what", "which", "where", "then", "than", "thing",
        "things", "stuff", "need", "needs", "want", "should", "maybe", "about", "abt", "before", "after", "today", "tomorrow",
        "fix", "add", "make", "get", "put", "use", "new", "old", "work", "works", "working", "change", "update", "check",
        "look", "see", "also", "just", "like", "does", "doesn", "don", "isn", "broken", "file", "code", "project", "app",
    ]

    static func keywords(in text: String) -> [String] {
        // Split names such as loginForm or login_form into their words.
        let spaced = text.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
        var seen = Set<String>(), words: [String] = []
        for part in spaced.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var word = String(part)
            if word.count > 4, word.hasSuffix("s"), !word.hasSuffix("ss") { word.removeLast() }
            if word.count >= 3, !ignored.contains(word), Int(word) == nil, seen.insert(word).inserted { words.append(word) }
        }
        return Array(words.prefix(12))
    }
}

/// Keeps passwords and keys out of what is sent to Claude.
enum Secrets {
    static func isPrivate(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        if [".env.example", ".env.sample", ".env.template"].contains(name) { return false }
        let ext = (name as NSString).pathExtension
        // Source code named after secrets is fine to read; data files with those names are not.
        let isData = ["", "json", "yml", "yaml", "toml", "txt", "ini", "xml", "plist", "csv", "conf", "cfg", "properties"].contains(ext)
        return name.hasPrefix(".env") || ext == "env"
            || ["pem", "key", "p12", "pfx", "keystore", "jks", "p8", "tfvars", "tfstate", "kdbx", "mobileprovision"].contains(ext)
            || name.hasPrefix("id_rsa") || name.hasPrefix("id_ed25519") || name.hasPrefix("id_ecdsa")
            || [".npmrc", ".netrc", ".pypirc", ".htpasswd", ".pgpass"].contains(name)
            || (isData && ["credential", "secret", "serviceaccount", "service-account", "password"].contains { name.contains($0) })
    }

    private static let patterns: [(String, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#, "[removed]"),
        (#"\b(sk-|sk_live_|sk_test_|rk_live_|ghp_|gho_|github_pat_|glpat-|xox[abprs]-|AKIA|AIza)[A-Za-z0-9_\-]{10,}"#, "[removed]"),
        (#"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]*"#, "[removed]"),
        (#"(://[^/\s:@]+:)[^@\s/]+@"#, "$1[removed]@"),
        (#"(?i)((?:api[_-]?key|secret|token|passw(?:or)?d|private[_-]?key)[\w-]*["']?\s*[:=]\s*)(["'])[^"'\n]{6,}\2"#, "$1$2[removed]$2"),
        (#"(?m)^(\s*(?:\d+:\s*)?(?:export\s+)?[A-Z0-9_]*(?:KEY|SECRET|TOKEN|PASSWORD|PASSWD)[A-Z0-9_]*\s*=\s*)(?!["'])\S{6,}"#, "$1[removed]"),
    ]

    static func redact(_ text: String) -> String {
        patterns.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }
}
