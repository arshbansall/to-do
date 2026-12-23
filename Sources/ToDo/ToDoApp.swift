import SwiftData
import SwiftUI
import TodoCore

@main @MainActor
struct ToDoApp: App {
    @State private var state = AppState()
    private let store = Result { try Self.openStore() }

    var body: some Scene {
        Window("To Do", id: "main") {
            switch store {
            case .success(let container):
                ContentView()
                    .environment(state)
                    .environment(state.rewrites)
                    .modelContainer(container)
                    .frame(minWidth: 1000, minHeight: 600)
            case .failure(let error):
                ContentUnavailableView("Your tasks couldn't be opened", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("Nothing was deleted. \(error.localizedDescription)"))
                    .frame(minWidth: 500, minHeight: 300)
            }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Task") { state.focusCapture += 1 }.keyboardShortcut("n")
            }
            CommandMenu("Group") {
                ForEach(Quadrant.allCases) { quadrant in
                    Button("Add to \(quadrant.name)") {
                        UserDefaults.standard.set(quadrant.rawValue, forKey: Preferences.quadrant)
                        state.focusCapture += 1
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(quadrant.rawValue))))
                }
            }
        }

        Settings { SettingsView() }
    }

    private static func openStore() throws -> ModelContainer {
        let url: URL
        if let path = ProcessInfo.processInfo.environment["TODO_STORE_PATH"] {
            url = URL(fileURLWithPath: path)
        } else {
            url = URL.applicationSupportDirectory.appending(path: "ToDo/ToDo.store")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ModelContainer(for: TodoItem.self, configurations: ModelConfiguration(url: url))
    }
}

enum Preferences {
    static let quadrant = "captureQuadrant"
    static let claudePath = "claudePath"
    static let recentAttachments = "recentAttachments"

    /// Remembers the last few attachments, since many tasks share one codebase.
    static func remember(_ attachment: Attachment) {
        let old = UserDefaults.standard.stringArray(forKey: recentAttachments) ?? []
        UserDefaults.standard.set(Array(([attachment.stored] + old.filter { $0 != attachment.stored }).prefix(6)), forKey: recentAttachments)
    }

    static var recents: [Attachment] {
        (UserDefaults.standard.stringArray(forKey: recentAttachments) ?? []).compactMap { Attachment(stored: $0) }
    }

    static func claude() throws -> ClaudeCLI {
        let custom = UserDefaults.standard.string(forKey: claudePath) ?? ""
        guard let url = ClaudeCLI.locate(custom: custom) else {
            throw RewriteError("Claude Code wasn't found. Set its location in Settings.")
        }
        return ClaudeCLI(executable: url)
    }
}

@MainActor @Observable
final class AppState {
    /// Goes up each time a menu command wants the capture box focused.
    var focusCapture = 0
    let rewrites = RewriteController { try Preferences.claude() }
}

extension Quadrant {
    var color: Color {
        switch self {
        case .doNow: .red
        case .plan: .blue
        case .quick: .orange
        case .later: .gray
        }
    }
}
