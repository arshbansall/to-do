import SwiftData
import XCTest
@testable import TodoCore

@MainActor
final class SkimTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("shop-\(UUID().uuidString)")
        for (path, text) in [
            "README.md": "# Shop\nAn online store.",
            "package.json": #"{"name":"shop","dependencies":{"next":"16"}}"#,
            "src/checkout/coupon.ts": "import x\nexport function applyCoupon(code: string) {\n  return code.trim()\n}\n",
            "src/auth/session.ts": "export const token = \"abcdef1234567890\"\nexport function refresh() {}\n",
            "src/pages/home.tsx": "export default function Home() { return null }\n",
            ".env": "STRIPE=hunter2hunter2 coupon\n",
            "node_modules/coupon/index.js": "coupon coupon\n",
            ".gitignore": ".env\nnode_modules\n",
        ] {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func git(_ arguments: String...) throws {
        let result = try Program.run(URL(fileURLWithPath: "/usr/bin/git"),
            ["-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false"] + arguments,
            in: root, environment: ["HOME": root.path, "PATH": "/usr/bin:/bin"], timeout: 20)
        XCTAssertEqual(result.status, 0, arguments.joined(separator: " "))
    }

    func testCodebase() throws {
        try git("init", "-q", "-b", "fix-coupons")
        try git("add", "-A")
        try git("commit", "-q", "-m", "Add coupon codes")
        try "changed".write(to: root.appendingPathComponent("src/pages/home.tsx"), atomically: true, encoding: .utf8)
        let text = try FolderSkim(root, words: ["coupon"]).read()
        XCTAssertTrue(text.contains("Code that matches words in the note:\nsrc/checkout/coupon.ts\n  2: export function applyCoupon"), text)
        for expected in ["Codebase: shop", "fix-coupons", "Add coupon codes", "An online store.", "\"next\"",
                         "Changed but not committed:\nsrc/pages/home.tsx"] { XCTAssertTrue(text.contains(expected), expected) }
        for hidden in ["hunter2", "node_modules/"] { XCTAssertFalse(text.contains(hidden), hidden) }
    }

    func testPlainFolder() throws {
        let text = try FolderSkim(root, words: ["coupon"]).read()
        XCTAssertTrue(text.hasPrefix("Folder: shop"))
        XCTAssertTrue(text.contains("src/checkout/coupon.ts"))
        for hidden in ["hunter2", "node_modules/"] { XCTAssertFalse(text.contains(hidden), hidden) }
    }

    func testDoesNotFollowLinksOutOfTheFolder() throws {
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).txt")
        try "coupon outsider".write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked.txt"), withDestinationURL: outside)
        try git("init", "-q")
        XCTAssertFalse(try FolderSkim(root, words: ["coupon"]).read().contains("outsider"))
    }

    func testFileAndKeywords() {
        let file = root.appendingPathComponent("src/checkout/coupon.ts")
        XCTAssertTrue(Skimmer.file(file, words: []).contains("applyCoupon"))
        XCTAssertFalse(Skimmer.file(root.appendingPathComponent(".env"), words: []).contains("hunter2"))
        XCTAssertEqual(Skimmer.keywords(in: "fix the loginForm errors on 2 pages"), ["login", "form", "error", "page"])
    }

    func testSecretsAreRemoved() {
        let samples = ["const apiKey = \"abcd1234efgh\"", "STRIPE_SECRET_KEY=abcd1234efgh", "12: DB_PASSWORD=abcd1234efgh",
                       "postgres://me:abcd1234efgh@host/db", "ghp_abcd1234efghabcd", "{\"password\": \"abcd1234efgh\"}"]
        for sample in samples { XCTAssertFalse(Secrets.redact(sample).contains("abcd1234efgh"), sample) }
        XCTAssertEqual(Secrets.redact("func refreshToken() { count = 1 }"), "func refreshToken() { count = 1 }")
        for name in [".env", ".env.local", "server.pem", "credentials.json", "id_rsa"] { XCTAssertTrue(Secrets.isPrivate(name), name) }
        for name in ["PasswordForm.tsx", "secrets.ts", ".env.example", "main.swift"] { XCTAssertFalse(Secrets.isPrivate(name), name) }
    }

    func testWebsite() throws {
        let url = URL(string: "https://example.com/docs")!
        let text = try WebSkim.excerpt(html: "<html><head><title>Billing &amp; plans</title></head><body><script>bad()</script><h1>Hello</h1></body></html>", url: url)
        XCTAssertTrue(text.contains("Title: Billing & plans"))
        XCTAssertTrue(text.contains("Hello"))
        XCTAssertFalse(text.contains("bad()"))
        XCTAssertThrowsError(try WebSkim.excerpt(html: "<title>Sign in - Google</title>", url: url))
    }

    /// Uses the real Claude login: LIVE_CLAUDE=1 swift test --filter testLiveCodebase
    func testLiveCodebase() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LIVE_CLAUDE"] == "1")
        let cli = ClaudeCLI(executable: try XCTUnwrap(ClaudeCLI.locate()))
        let container = try ModelContainer(for: TodoItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        defer { withExtendedLifetime(container) {} }
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
        let cases = [("rewrite all btn shld show progress count", project), ("search in done col ignore accents", project),
                     ("timeout too long for claude", project), ("buy milk", project), ("coupon thing breaks w spaces", root.path),
                     ("read this b4 fri", "https://example.com")]
        try await withThrowingTaskGroup(of: String.self) { group in
            for (note, place) in cases {
                let item = TodoItem(text: note, quadrant: .doNow)
                item.attach(Attachment(stored: place))
                let request = RewriteRequest(item)
                group.addTask {
                    var request = request
                    let start = Date()
                    request.work = try await Skimmer.skim(request)
                    let skim = Date().timeIntervalSince(start)
                    let result = try await cli.rewrite(request)
                    return "LIVE \(note) [skim \(String(format: "%.1f", skim))s, \(request.work?.count ?? 0) chars]\n  -> \(result)"
                }
            }
            for try await line in group { print(line) }
        }
    }

    /// Vague notes should get a question and clear ones shouldn't. Uses the real Claude login.
    func testLiveQuestions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_CLAUDE"] == "1")
        let cli = ClaudeCLI(executable: try XCTUnwrap(ClaudeCLI.locate()))
        let container = try ModelContainer(for: TodoItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        defer { withExtendedLifetime(container) {} }
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
        let cases: [(String, String?, Bool)] = [
            ("make it faster", project, true), ("clean this up", project, true), ("fix the bug", project, true),
            ("fix that thing sam said", nil, true),
            ("undo rewrite loses the question", project, false), ("pdf only reads first few pgs, want more", project, false),
            ("write readme", project, false), ("learn piano", nil, false), ("dentist appt", nil, false), ("sort garage", nil, false),
        ]
        var wrong = 0
        try await withThrowingTaskGroup(of: (String, Bool, Rewrite).self) { group in
            for (note, place, shouldAsk) in cases {
                let item = TodoItem(text: note, quadrant: .doNow)
                item.attach(Attachment(stored: place))
                let request = RewriteRequest(item)
                group.addTask {
                    var request = request
                    request.work = try await Skimmer.skim(request)
                    return (note, shouldAsk, try await cli.rewrite(request))
                }
            }
            for try await (note, shouldAsk, result) in group {
                let right = result.question.isEmpty != shouldAsk
                if !right { wrong += 1 }
                print("LIVE \(right ? "ok   " : "WRONG") \(note) -> \(result.title) | \(result.details) | \(result.question)")
            }
        }
        XCTAssertLessThanOrEqual(wrong, 1)
    }
}
