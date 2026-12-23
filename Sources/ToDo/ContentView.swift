import SwiftData
import SwiftUI
import TodoCore

@MainActor
struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(RewriteController.self) private var rewrites
    @Query private var items: [TodoItem]
    @State private var now = Date.now

    var body: some View {
        VStack(spacing: 0) {
            CaptureBar()
            Divider()
            HStack(spacing: 0) {
                TodayColumn(items: items, now: now).frame(width: 270)
                Divider()
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow { panel(.doNow); panel(.plan) }
                    GridRow { panel(.quick); panel(.later) }
                }
                .padding(12)
                Divider()
                DoneColumn(items: items, now: now).frame(width: 270)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            let waiting = Lists.needsRewrite(items)
            Button {
                Task { await rewrites.rewriteAll(waiting) }
            } label: {
                if rewrites.isRewritingAll {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Rewriting…") }
                } else {
                    Label(waiting.isEmpty ? "Rewrite all" : "Rewrite all (\(waiting.count))", systemImage: "sparkles")
                        .labelStyle(.titleAndIcon)
                }
            }
            .disabled(waiting.isEmpty || rewrites.isRewritingAll)
            .help("Rewrite every task Claude hasn't rewritten yet")
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in now = .now }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in now = .now }
    }

    private func panel(_ quadrant: Quadrant) -> some View {
        QuadrantPanel(quadrant: quadrant, items: Lists.active(items, in: quadrant)) { ids in
            for item in items where ids.contains(item.id.uuidString) { Lists.place(item, in: quadrant, among: items) }
            try? context.save()
        }
    }
}

@MainActor
struct CaptureBar: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var state
    @AppStorage(Preferences.quadrant) private var quadrantRaw = Quadrant.doNow.rawValue
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle((Quadrant(rawValue: quadrantRaw) ?? .doNow).color)
                .font(.title2)
            TextField("What needs to get done? Rough is fine.", text: $text)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($focused)
                .onSubmit { add() }
            Picker("Group", selection: $quadrantRaw) {
                ForEach(Quadrant.allCases) { Text($0.name).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Cmd+1 to Cmd+4")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear { focused = true }
        .onChange(of: state.focusCapture) { focused = true }
    }

    private func add() {
        let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return }
        context.insert(TodoItem(text: note, quadrant: Quadrant(rawValue: quadrantRaw) ?? .doNow))
        try? context.save()
        text = ""
        focused = true
    }
}

@MainActor
struct QuadrantPanel: View {
    let quadrant: Quadrant
    let items: [TodoItem]
    let onDrop: ([String]) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(quadrant.color).frame(width: 9, height: 9)
                Text(quadrant.name).font(.headline)
                Text(quadrant.meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text("\(items.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            if items.isEmpty {
                Text("Nothing here").font(.callout).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) { ForEach(items) { TaskCard(item: $0) } }
                        .padding([.horizontal, .bottom], 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(quadrant.color.opacity(targeted ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in onDrop(ids); return true } isTargeted: { targeted = $0 }
    }
}

@MainActor
struct TodayColumn: View {
    @Environment(\.modelContext) private var context
    let items: [TodoItem]
    let now: Date
    @State private var targeted = false

    var body: some View {
        let today = Lists.today(items, now: now)
        let leftOver = Lists.leftOver(items, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today").font(.title2.bold())
                    Text(now, format: .dateTime.weekday(.wide).month().day()).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
                if today.isEmpty && leftOver.isEmpty {
                    Text("Drag tasks here, or click the sun on a task, to plan your day.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(today) { TaskCard(item: $0, compact: true) }
                if !leftOver.isEmpty {
                    Text("Left over").font(.headline).padding(.top, 10)
                    ForEach(leftOver) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            TaskCard(item: item, compact: true)
                            HStack {
                                Button("Keep for today") { item.plannedFor = .now; try? context.save() }
                                Button("Put back") { item.plannedFor = nil; try? context.save() }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .background(Color.accentColor.opacity(targeted ? 0.12 : 0))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            for item in items where ids.contains(item.id.uuidString) { item.plannedFor = .now }
            try? context.save()
            return true
        } isTargeted: { targeted = $0 }
    }
}

@MainActor
struct DoneColumn: View {
    let items: [TodoItem]
    let now: Date
    @State private var search = ""
    @State private var opened: Set<Date> = []

    var body: some View {
        let days = Lists.done(items, matching: search)
        let today = Calendar.current.startOfDay(for: now)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Done").font(.title2.bold())
                    Spacer()
                    Text("\(items.filter(\.isDone).count) in all").font(.callout).foregroundStyle(.secondary)
                }
                TextField("Search finished tasks", text: $search).textFieldStyle(.roundedBorder)
            }
            .padding([.horizontal, .top], 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if days.isEmpty {
                        Text(search.isEmpty ? "Finished tasks stay here." : "No matches.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(days) { day in
                        DisclosureGroup(isExpanded: expanded(day.day, today: today)) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(day.items) { DoneRow(item: $0) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                        } label: {
                            HStack {
                                if day.day == today { Text("Today") } else {
                                    Text(day.day, format: .dateTime.weekday().month().day())
                                }
                                Spacer()
                                Text("\(day.items.count)").foregroundStyle(.secondary)
                            }
                            .font(.headline)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .bottom], 14)
            }
        }
    }

    /// Today starts open and earlier days start folded; `opened` holds the days flipped from that.
    private func expanded(_ day: Date, today: Date) -> Binding<Bool> {
        Binding {
            !search.isEmpty || (day == today) != opened.contains(day)
        } set: { _ in
            if search.isEmpty { opened.formSymmetricDifference([day]) }
        }
    }
}
