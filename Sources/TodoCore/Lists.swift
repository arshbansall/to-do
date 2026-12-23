import Foundation

public struct DoneDay: Identifiable {
    public let day: Date
    public let items: [TodoItem]
    public var id: Date { day }
}

/// Splits the full task list into what each column shows.
public enum Lists {
    public static func active(_ items: [TodoItem], in quadrant: Quadrant) -> [TodoItem] {
        items.filter { !$0.isDone && $0.quadrant == quadrant }.sorted { ($0.sortKey, $0.createdAt) < ($1.sortKey, $1.createdAt) }
    }

    public enum Side: Sendable { case above, below }

    /// Puts a task in a group, next to `neighbor` or at the end.
    public static func place(_ item: TodoItem, in quadrant: Quadrant, _ side: Side = .below, _ neighbor: TodoItem? = nil,
                             among items: [TodoItem]) {
        guard neighbor?.id != item.id else { return }
        var order = active(items, in: quadrant).filter { $0.id != item.id }
        let index = neighbor.flatMap { neighbor in order.firstIndex { $0.id == neighbor.id } }
        order.insert(item, at: index.map { side == .above ? $0 : $0 + 1 } ?? order.count)
        if item.quadrant != quadrant { item.move(to: quadrant) }
        // Hand the same sort keys out again in the new order. They never pass the current time, so new tasks still go last.
        var last = -Double.infinity
        for (task, key) in zip(order, order.map(\.sortKey).sorted()) {
            last = max(key, last.nextUp)
            task.position = last
        }
    }

    /// Moves a task one place up or down within its group.
    public static func nudge(_ item: TodoItem, _ side: Side, among items: [TodoItem]) {
        let order = active(items, in: item.quadrant)
        guard let index = order.firstIndex(where: { $0.id == item.id }) else { return }
        let other = side == .above ? index - 1 : index + 1
        if order.indices.contains(other) { place(item, in: item.quadrant, side, order[other], among: items) }
    }

    public static func today(_ items: [TodoItem], now: Date = .now, calendar: Calendar = .current) -> [TodoItem] {
        let start = calendar.startOfDay(for: now)
        return planned(items).filter { $0.plannedFor! >= start }
    }

    public static func leftOver(_ items: [TodoItem], now: Date = .now, calendar: Calendar = .current) -> [TodoItem] {
        let start = calendar.startOfDay(for: now)
        return planned(items).filter { $0.plannedFor! < start }
    }

    public static func needsRewrite(_ items: [TodoItem]) -> [TodoItem] {
        items.filter { !$0.isDone && $0.rewrittenAt == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    public static func done(_ items: [TodoItem], matching search: String = "", calendar: Calendar = .current) -> [DoneDay] {
        let search = search.trimmingCharacters(in: .whitespaces)
        let matches = items.filter { item in
            item.isDone && (search.isEmpty || [item.title, item.details, item.originalText]
                .contains { $0.localizedCaseInsensitiveContains(search) })
        }
        return Dictionary(grouping: matches) { calendar.startOfDay(for: $0.completedAt!) }
            .map { DoneDay(day: $0.key, items: $0.value.sorted { $0.completedAt! > $1.completedAt! }) }
            .sorted { $0.day > $1.day }
    }

    private static func planned(_ items: [TodoItem]) -> [TodoItem] {
        items.filter { !$0.isDone && $0.plannedFor != nil }
            .sorted { ($0.quadrantRaw, $0.sortKey) < ($1.quadrantRaw, $1.sortKey) }
    }
}
