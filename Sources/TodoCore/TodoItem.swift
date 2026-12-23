import Foundation
import SwiftData

public enum Quadrant: Int, CaseIterable, Identifiable, Sendable {
    case doNow = 1, plan, quick, later

    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .doNow: "Do now"
        case .plan: "Plan"
        case .quick: "Quick"
        case .later: "Later"
        }
    }

    public var meaning: String {
        switch self {
        case .doNow: "Important, urgent"
        case .plan: "Important, not urgent"
        case .quick: "Urgent, not important"
        case .later: "Neither, still needs doing"
        }
    }

    /// Name used in Claude's JSON output.
    var key: String {
        switch self {
        case .doNow: "do_now"
        case .plan: "plan"
        case .quick: "quick"
        case .later: "later"
        }
    }

    init?(key: String) {
        guard let match = Self.allCases.first(where: { $0.key == key }) else { return nil }
        self = match
    }
}

@Model
public final class TodoItem {
    @Attribute(.unique) public var id: UUID = UUID()
    /// Exactly what the user typed. Never changed after creation.
    public private(set) var originalText: String = ""
    public private(set) var title: String = ""
    public private(set) var details: String = ""
    /// What Claude needs to know to make the task clear. Empty when nothing is missing.
    public var question: String = ""
    /// Earlier questions and the user's answers, sent along with later rewrites.
    public private(set) var answers: String = ""
    public private(set) var previousTitle: String?
    public private(set) var previousDetails: String?
    public private(set) var quadrantRaw: Int = Quadrant.doNow.rawValue
    public private(set) var suggestedQuadrantRaw: Int?
    public private(set) var createdAt: Date = Date()
    public var plannedFor: Date?
    public private(set) var completedAt: Date?
    public private(set) var rewrittenAt: Date?
    /// A file path or web address. See `Attachment`.
    public private(set) var attachmentRaw: String?
    /// Set once the user rearranges a group. Until then, tasks sort by when they were added.
    var position: Double?

    public init(text: String, quadrant: Quadrant, now: Date = .now) {
        originalText = text
        title = text
        quadrantRaw = quadrant.rawValue
        createdAt = now
    }

    public var quadrant: Quadrant { Quadrant(rawValue: quadrantRaw) ?? .doNow }
    public var suggestedQuadrant: Quadrant? { suggestedQuadrantRaw.flatMap(Quadrant.init(rawValue:)) }
    public var isDone: Bool { completedAt != nil }
    public var canUndoRewrite: Bool { previousTitle != nil }

    var sortKey: Double { position ?? createdAt.timeIntervalSinceReferenceDate }
    public var attachment: Attachment? { Attachment(stored: attachmentRaw) }
    public func attach(_ attachment: Attachment?) { attachmentRaw = attachment?.stored }

    public func move(to quadrant: Quadrant) {
        quadrantRaw = quadrant.rawValue
        suggestedQuadrantRaw = nil
    }

    public func dismissSuggestion() { suggestedQuadrantRaw = nil }

    public func setDone(_ done: Bool, now: Date = .now) {
        completedAt = done ? now : nil
    }

    public func edit(title: String, details: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        self.title = title
        self.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        previousTitle = nil
        previousDetails = nil
    }

    public func answer(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !question.isEmpty else { return }
        answers += "Q: \(question)\nA: \(text)\n"
        question = ""
    }

    public func apply(_ rewrite: Rewrite, now: Date = .now) {
        previousTitle = title
        previousDetails = details
        title = rewrite.title
        details = rewrite.details
        question = rewrite.question
        suggestedQuadrantRaw = rewrite.quadrant == quadrant ? nil : rewrite.quadrant?.rawValue
        rewrittenAt = now
    }

    public func undoRewrite() {
        guard let previousTitle else { return }
        title = previousTitle
        details = previousDetails ?? ""
        question = ""
        suggestedQuadrantRaw = nil
        self.previousTitle = nil
        previousDetails = nil
        rewrittenAt = nil
    }
}
