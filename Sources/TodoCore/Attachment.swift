import Foundation

/// The file, folder or website a task is about. Stored on the task as plain text.
public enum Attachment: Equatable, Sendable {
    case path(URL)
    case link(URL)

    public init?(stored: String?) {
        guard let stored, !stored.isEmpty else { return nil }
        if stored.hasPrefix("/") { self = .path(URL(fileURLWithPath: stored)) }
        else if let url = Self.webURL(stored) { self = .link(url) }
        else { return nil }
    }

    /// Accepts what people drop or paste: a file, a web address, or an address without "https://".
    public init?(url: URL) {
        if url.isFileURL { self = .path(url.standardizedFileURL) }
        else if let web = Self.webURL(url.absoluteString) { self = .link(web) }
        else { return nil }
    }

    public var stored: String {
        switch self {
        case .path(let url): url.path
        case .link(let url): url.absoluteString
        }
    }

    public var url: URL {
        switch self { case .path(let url), .link(let url): url }
    }

    public var name: String {
        switch self {
        case .path(let url): return url.lastPathComponent
        case .link(let url):
            let host = (url.host ?? "").replacingOccurrences(of: "www.", with: "", options: .anchored)
            let last = url.pathComponents.last ?? "/"
            return last == "/" ? host : "\(host)/…/\(last)".replacingOccurrences(of: "/…/", with: url.pathComponents.count > 2 ? "/…/" : "/")
        }
    }

    public var isFolder: Bool {
        guard case .path(let url) = self else { return false }
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
    }

    public static func webURL(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host, ["http", "https"].contains(url.scheme?.lowercased()),
              host.contains(".") || host == "localhost" else { return nil }
        return url
    }
}
