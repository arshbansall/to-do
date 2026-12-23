import Foundation

public struct DoneDay: Identifiable {
    public let day: Date
    public let items: [TodoItem]
    public var id: Date { day }
}

/// Splits the full task list into what each column shows.
public enum Lists {
    public static func active(_ items: [TodoItem], in quadrant: Quadrant) -> [TodoItem] {
        items.filter { !$0.isDone && $0.quadrant == quadrant }.sorted { $0.createdAt < $1.createdAt }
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
            .sorted { ($0.quadrantRaw, $0.createdAt) < ($1.quadrantRaw, $1.createdAt) }
    }
}
