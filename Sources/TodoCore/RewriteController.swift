import Foundation
import Observation

/// Runs rewrites and tracks which tasks are in progress or failed.
@MainActor @Observable
public final class RewriteController {
    public private(set) var working: Set<UUID> = []
    public private(set) var errors: [UUID: String] = [:]
    public private(set) var isRewritingAll = false

    private let makeRewriter: @MainActor () throws -> any Rewriter

    public init(makeRewriter: @escaping @MainActor () throws -> any Rewriter) {
        self.makeRewriter = makeRewriter
    }

    public func clearError(for item: TodoItem) { errors[item.id] = nil }

    public func rewrite(_ item: TodoItem) async {
        guard item.modelContext != nil, !item.isDone else { return }
        let id = item.id
        guard working.insert(id).inserted else { return }
        defer { working.remove(id) }
        errors[id] = nil

        let request = RewriteRequest(item)
        do {
            let result = try await makeRewriter().rewrite(request)
            guard item.modelContext != nil, !item.isDeleted, !item.isDone else { return }
            // An edit or move made while Claude was working wins.
            guard RewriteRequest(item) == request else {
                errors[id] = "You changed this task while Claude was working, so your version was kept."
                return
            }
            item.apply(result)
            try? item.modelContext?.save()
        } catch {
            errors[id] = error.localizedDescription
        }
    }

    public func rewriteAll(_ items: [TodoItem]) async {
        guard !isRewritingAll else { return }
        isRewritingAll = true
        defer { isRewritingAll = false }
        var queue = items[...]
        // Three workers share the queue; everything here stays on the main actor.
        let workers = (0..<3).map { _ in
            Task { @MainActor in
                while let next = queue.popFirst() { await self.rewrite(next) }
            }
        }
        for worker in workers { await worker.value }
    }
}
