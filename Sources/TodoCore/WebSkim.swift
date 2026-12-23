import Foundation

enum WebSkim {
    static func read(_ url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("text/html,text/plain;q=0.9", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let unreadable = RewriteError("the website couldn't be read")
        var data = Data()
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  (http.mimeType ?? "text/html").hasPrefix("text/") else { throw unreadable }
            for try await byte in bytes {
                data.append(byte)
                if data.count >= 600_000 { break }
            }
        } catch { throw unreadable }
        return try excerpt(html: String(decoding: data, as: UTF8.self), url: url)
    }

    static func excerpt(html: String, url: URL) throws -> String {
        let title = first(#"<title[^>]*>([\s\S]*?)</title>"#, in: html).map(clean) ?? ""
        if title.range(of: #"^\W*(sign in|log ?in|just a moment)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            throw RewriteError("the website needs you to sign in")
        }
        let summary = first(#"<meta[^>]+name=["']description["'][^>]+content=["']([^"']*)"#, in: html).map(clean) ?? ""
        let body = clean(html.replacingOccurrences(
            of: #"(?i)<(script|style|head|nav|footer|svg|noscript)\b[\s\S]*?</\1>|<!--[\s\S]*?-->"#,
            with: " ", options: .regularExpression))
        return ["Website: \(url.host ?? "")\(url.path)", "Title: \(title)", "Summary: \(summary)",
                "Start of the page:\n\(body.prefix(4_000))"].joined(separator: "\n\n")
    }

    private static func first(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func clean(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (code, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: code, with: character)
        }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}
