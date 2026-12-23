import SwiftData
import SwiftUI
import TodoCore
import UniformTypeIdentifiers

@MainActor
struct TaskCard: View {
    @Environment(\.modelContext) private var context
    @Environment(RewriteController.self) private var rewrites
    @Bindable var item: TodoItem
    /// The Today column repeats tasks, so it leaves out Claude's follow-ups.
    var compact = false
    @State private var hovering = false
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var answer = ""
    @State private var addingLink = false
    @State private var link = ""
    @State private var dropHint: CardDrop.Hint?
    @State private var height: CGFloat = 0
    @State private var openFailed = false

    private var working: Bool { rewrites.working.contains(item.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { withAnimation { item.setDone(true); save() } } label: {
                Image(systemName: "circle").font(.title3).foregroundStyle(item.quadrant.color)
            }
            .buttonStyle(.plain)
            .help("Mark as done")
            .accessibilityLabel("Mark \(item.title) as done")

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                if !item.details.isEmpty {
                    Text(item.details).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let attachment = item.attachment { chip(attachment) }
                if !compact { followUps }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actions
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator.opacity(hovering ? 1 : 0.5)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: dropHint == .attach ? 2 : 0))
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { editing = true }
        .contextMenu { menuItems }
        .draggable(item.id.uuidString)
        // The space around the card is part of its drop area, so there are no gaps between cards.
        .padding(.vertical, compact ? 0 : 3)
        .overlay(alignment: dropHint == .above ? .top : .bottom) {
            if dropHint == .above || dropHint == .below { Capsule().fill(Color.accentColor).frame(height: 3) }
        }
        .background(GeometryReader { area in
            Color.clear.onAppear { height = area.size.height }.onChange(of: area.size.height) { height = area.size.height }
        })
        .contentShape(Rectangle())
        .onDrop(of: CardDrop.types, delegate: CardDrop(height: height, hint: $dropHint, perform: receiveDrop))
        .sheet(isPresented: $editing) { EditSheet(item: item) }
        .confirmationDialog("Delete \"\(item.title)\"?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { context.delete(item); save() }
        } message: { Text("This can't be undone.") }
    }

    private func chip(_ attachment: Attachment) -> some View {
        Button { open(attachment) } label: {
            Label(attachment.name, systemImage: attachment.symbol).font(.caption).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(.quaternary.opacity(0.6), in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Open \(attachment.stored)")
        .alert("\(attachment.name) couldn't be opened", isPresented: $openFailed) {} message: {
            Text("It may have been moved or deleted. You can attach it again from the task's menu.")
        }
    }

    @ViewBuilder private var followUps: some View {
        if !item.question.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label(item.question, systemImage: "questionmark.circle").font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    TextField("Answer, then press Return", text: $answer)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendAnswer() }
                    Button("Skip") { item.question = ""; save() }
                }
                .controlSize(.small)
                .disabled(working)
            }
            .padding(.top, 2)
        }
        if let suggested = item.suggestedQuadrant {
            HStack(spacing: 6) {
                Button("Move to \(suggested.name)") { withAnimation { item.move(to: suggested); save() } }
                Button("Keep here") { item.dismissSuggestion(); save() }.buttonStyle(.borderless)
            }
            .controlSize(.small)
            .help("Claude thinks this fits \(suggested.name) better")
        }
        if let notice = rewrites.notices[item.id] {
            HStack(alignment: .top, spacing: 6) {
                Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Dismiss") { rewrites.clearError(for: item) }.buttonStyle(.borderless).controlSize(.small)
            }
        }
        if let error = rewrites.errors[item.id] {
            HStack(alignment: .top, spacing: 6) {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { rewrite() }.controlSize(.small)
                Button("Dismiss") { rewrites.clearError(for: item) }.buttonStyle(.borderless).controlSize(.small)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if working {
                ProgressView().controlSize(.small).help("Claude is rewriting this")
            } else if !compact {
                Button { rewrite() } label: { Image(systemName: "sparkles") }
                    .help("Rewrite with Claude")
                    .accessibilityLabel("Rewrite with Claude")
            }
            if !compact && item.attachment == nil {
                Menu { attachItems } label: { Image(systemName: "paperclip") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Attach the codebase, file or website this is about")
                    .accessibilityLabel("Attach")
            }
            Button { toggleToday() } label: {
                Image(systemName: item.plannedFor == nil ? "sun.max" : "sun.max.fill")
                    .foregroundStyle(item.plannedFor == nil ? Color.secondary : .orange)
            }
            .help(item.plannedFor == nil ? "Add to Today" : "Remove from Today")
            .accessibilityLabel(item.plannedFor == nil ? "Add to Today" : "Remove from Today")
            Menu { menuItems } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .popover(isPresented: $addingLink) {
            HStack {
                TextField("Paste a web address", text: $link).textFieldStyle(.roundedBorder).frame(width: 260)
                    .onSubmit { attachLink() }
                Button("Attach") { attachLink() }.disabled(Attachment.webURL(link) == nil)
            }
            .padding(12)
        }
    }

    @ViewBuilder private var attachItems: some View {
        Button("File or folder…") { chooseFile() }
        Button("Website…") {
            let copied = NSPasteboard.general.string(forType: .string) ?? ""
            link = copied.hasPrefix("http") && Attachment.webURL(copied) != nil ? copied : ""
            addingLink = true
        }
        let recents = Preferences.recents
        if !recents.isEmpty {
            Section("Recent") {
                ForEach(recents, id: \.stored) { recent in
                    Button { attach(recent) } label: { Label(recent.name, systemImage: recent.symbol) }
                }
            }
        }
    }

    @ViewBuilder private var menuItems: some View {
        Button("Edit…") { editing = true }
        Button("Rewrite with Claude") { rewrite() }.disabled(working)
        if item.canUndoRewrite { Button("Undo rewrite") { item.undoRewrite(); save() } }
        Button(item.plannedFor == nil ? "Add to Today" : "Remove from Today") { toggleToday() }
        Menu(item.attachment == nil ? "Attach" : "Change attachment") { attachItems }
        if item.attachment != nil { Button("Remove attachment") { item.attach(nil); save() } }
        if !compact {
            Button("Move up") { nudge(.above) }
            Button("Move down") { nudge(.below) }
        }
        Menu("Move to") {
            ForEach(Quadrant.allCases.filter { $0 != item.quadrant }) { quadrant in
                Button(quadrant.name) { withAnimation { item.move(to: quadrant); save() } }
            }
        }
        Divider()
        Button("Delete…", role: .destructive) { confirmingDelete = true }
    }

    private func save() { try? context.save() }
    private func rewrite() { Task { await rewrites.rewrite(item) } }

    private func nudge(_ side: Lists.Side) {
        guard let all = try? context.fetch(FetchDescriptor<TodoItem>()) else { return }
        withAnimation { Lists.nudge(item, side, among: all); save() }
    }

    private func toggleToday() {
        withAnimation { item.plannedFor = item.plannedFor == nil ? .now : nil; save() }
    }

    private func attach(_ attachment: Attachment) {
        item.attach(attachment)
        rewrites.clearError(for: item)
        Preferences.remember(attachment)
        save()
    }

    private func attachLink() {
        guard let url = Attachment.webURL(link) else { return }
        attach(.link(url))
        addingLink = false
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.prompt = "Attach"
        panel.message = "Choose the codebase, folder or file this task is about."
        if panel.runModal() == .OK, let url = panel.url, let attachment = Attachment(url: url) { attach(attachment) }
    }

    private func receiveDrop(_ providers: [NSItemProvider], side: Lists.Side) -> Bool {
        if let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let attachment = Attachment(url: url) else { return }
                Task { @MainActor in attach(attachment) }
            }
            return true
        }
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else { return false }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let id = text.flatMap(UUID.init(uuidString:)) else { return }
            Task { @MainActor in receiveTask(id, side: side) }
        }
        return true
    }

    private func receiveTask(_ id: UUID, side: Lists.Side) {
        guard id != item.id, let all = try? context.fetch(FetchDescriptor<TodoItem>()),
              let moved = all.first(where: { $0.id == id }) else { return }
        withAnimation {
            if compact { moved.plannedFor = .now } else { Lists.place(moved, in: item.quadrant, side, item, among: all) }
            save()
        }
    }

    private func open(_ attachment: Attachment) {
        if !NSWorkspace.shared.open(attachment.url) { openFailed = true }
    }

    private func sendAnswer() {
        guard !answer.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        item.answer(answer)
        answer = ""
        save()
        rewrite()
    }
}

/// Follows a drag over a card to show what dropping would do.
struct CardDrop: DropDelegate {
    enum Hint { case attach, above, below }
    static let types: [UTType] = [.fileURL, .url, .utf8PlainText]

    let height: CGFloat
    @Binding var hint: Hint?
    let perform: ([NSItemProvider], Lists.Side) -> Bool

    private func side(_ info: DropInfo) -> Lists.Side { info.location.y < height / 2 ? .above : .below }

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: Self.types) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let isAttachment = info.hasItemsConforming(to: [.fileURL, .url])
        hint = isAttachment ? .attach : side(info) == .above ? .above : .below
        return DropProposal(operation: isAttachment ? .copy : .move)
    }

    func dropExited(info: DropInfo) { hint = nil }

    func performDrop(info: DropInfo) -> Bool {
        hint = nil
        return perform(info.itemProviders(for: Self.types), side(info))
    }
}

extension Attachment {
    var symbol: String {
        switch self {
        case .link: "link"
        case .path: isFolder ? "folder" : "doc"
        }
    }
}

@MainActor
struct DoneRow: View {
    @Environment(\.modelContext) private var context
    let item: TodoItem

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { withAnimation { item.setDone(false); try? context.save() } } label: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .buttonStyle(.plain)
            .help("Move back to \(item.quadrant.name)")
            .accessibilityLabel("Mark \(item.title) as not done")
            Text(item.title).font(.callout).fixedSize(horizontal: false, vertical: true)
                .help(item.details.isEmpty ? item.originalText : item.details)
        }
    }
}

@MainActor
struct EditSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let item: TodoItem
    @State private var title = ""
    @State private var details = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit task").font(.headline)
            TextField("Title", text: $title)
            VStack(alignment: .leading, spacing: 4) {
                Text("Description").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $details)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .frame(height: 96)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
                    .accessibilityLabel("Description")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("What you first wrote").font(.caption).foregroundStyle(.secondary)
                Text(item.originalText).font(.callout).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if title != item.title || details != item.details {
                        item.edit(title: title, details: details)
                        try? context.save()
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 440)
        .onAppear { title = item.title; details = item.details }
    }
}

@MainActor
struct SettingsView: View {
    @AppStorage(Preferences.claudePath) private var path = ""
    @State private var status = ""
    @State private var testing = false

    var body: some View {
        Form {
            TextField("Claude Code location", text: $path, prompt: Text(ClaudeCLI.locate()?.path ?? "Not found"))
            Text("Leave empty to find it automatically. Rewrites use your Claude login and count toward your plan's limits.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Test") { test() }.disabled(testing)
                if testing { ProgressView().controlSize(.small) }
                Text(status).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func test() {
        testing = true
        status = ""
        let request = RewriteRequest(TodoItem(text: "buy milk", quadrant: .quick))
        Task {
            do {
                _ = try await Preferences.claude().rewrite(request)
                status = "Working. Claude rewrote a sample task."
            } catch { status = error.localizedDescription }
            testing = false
        }
    }
}
