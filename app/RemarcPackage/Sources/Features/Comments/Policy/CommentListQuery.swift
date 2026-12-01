import CoreLocalization
import Foundation

/// List display mode: task workflow or reusable Snippets.
public enum CommentListMode: String, Sendable {
    case tasks, snippets
}

/// Status buckets offered by the task list filter bar. Plain clicks solo a bucket
/// (clicking the soloed one restores `taskDefault`); additive clicks combine buckets
/// and fall back to `taskDefault` when emptied. Snippets have their own list mode.
public enum CommentStatusFilter: String, CaseIterable, Sendable {
    case open
    case reusable = "handedOff"
    case inProgress
    case deferred

    /// UI display order for the task list filter bar.
    /// Kept separate from `allCases` so persisted filter storage stays unchanged.
    public static let displayOrder: [CommentStatusFilter] = [.open, .inProgress, .deferred]

    /// Default selection in Tasks mode; selection is never empty.
    public static let taskDefault: Set<CommentStatusFilter> = [.open, .inProgress]

    public var title: String {
        switch self {
        case .open: return L10n.tr("Open")
        case .reusable: return L10n.tr("Snippets")
        case .inProgress: return L10n.tr("In Progress")
        case .deferred: return L10n.tr("On Hold")
        }
    }

    public var help: String {
        switch self {
        case .open: return L10n.tr("Comments nobody has started on")
        case .reusable: return L10n.tr("Copied text you reuse often")
        case .inProgress: return L10n.tr("Comments currently in development")
        case .deferred: return L10n.tr("Comments set aside and skipped when starting")
        }
    }

    /// Phrase for empty states, e.g. "No in-progress comments".
    public var emptyStateTitle: String {
        switch self {
        case .open: return L10n.tr("No open comments")
        case .reusable: return L10n.tr("No snippets in this session")
        case .inProgress: return L10n.tr("No in-progress comments")
        case .deferred: return L10n.tr("No comments on hold")
        }
    }

    public func includes(_ status: CommentStatus) -> Bool {
        switch self {
        case .open: return status == .open
        case .reusable: return status == .reusable
        case .inProgress: return status == .inProgress
        case .deferred: return status == .deferred
        }
    }

    /// Reads a selection persisted by `storageValue(of:)`, ignoring unknown entries.
    public static func selection(from storageValue: String) -> Set<CommentStatusFilter> {
        Set(storageValue.split(separator: ",").compactMap { CommentStatusFilter(rawValue: String($0)) })
    }

    /// Stored selection for the task list: drops Snippets (they have their own mode) and never returns empty.
    public static func taskSelection(from storageValue: String) -> Set<CommentStatusFilter> {
        var parsed = selection(from: storageValue)
        parsed.remove(.reusable)
        return parsed.isEmpty ? taskDefault : parsed
    }

    /// Plain click solos a status (clicking the soloed one restores the default);
    /// additive (⌘) click toggles it, falling back to the default when emptied.
    public static func pressing(
        _ filter: CommentStatusFilter,
        in selection: Set<CommentStatusFilter>,
        additive: Bool
    ) -> Set<CommentStatusFilter> {
        let base = selection.subtracting([.reusable])
        guard filter != .reusable else {
            return base.isEmpty ? taskDefault : base
        }
        if additive {
            var updated = base
            if updated.contains(filter) {
                updated.remove(filter)
            } else {
                updated.insert(filter)
            }
            return updated.isEmpty ? taskDefault : updated
        }
        if base == [filter] {
            return taskDefault
        }
        return [filter]
    }

    public static func storageValue(of selection: Set<CommentStatusFilter>) -> String {
        allCases.filter { selection.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}

/// Pure list logic behind the comment panel: search matching, status counts,
/// ordering and per-session grouping. Kept free of SwiftUI so it is testable.
public enum CommentListQuery {
    package static let searchOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// The complete list after filtering, including cards outside the scroll viewport.
    /// Nonempty searches retain the existing behavior of looking across all statuses.
    public static func visibleComments(
        in comments: [Comment],
        statuses: Set<CommentStatusFilter>,
        mode: CommentListMode = .tasks,
        terms: [String],
        sessionName: String?,
        newestFirst: Bool
    ) -> [Comment] {
        let matched = sorted(
            comments.filter { matches($0, terms: terms, sessionName: sessionName) },
            newestFirst: newestFirst
        )
        guard terms.isEmpty else {
            return unresolvedFirst(matched)
        }
        switch mode {
        case .snippets:
            return matched.filter { $0.status == .reusable }
        case .tasks:
            let taskComments = matched.filter { $0.status != .reusable }
            return taskOrder(filtered(taskComments, statuses: statuses))
        }
    }

    /// Whitespace-separated terms. Every term must match some field.
    public static func searchTerms(from query: String) -> [String] {
        query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    public static func matches(_ comment: Comment, terms: [String], sessionName: String?) -> Bool {
        guard !terms.isEmpty else { return true }
        return matches(fields: searchableFields(of: comment, sessionName: sessionName), terms: terms)
    }

    public static func matches(_ session: Session, terms: [String]) -> Bool {
        guard !terms.isEmpty else { return true }
        var fields = [session.name, session.id.uuidString]
        if session.isInbox { fields.append(L10n.tr("Inbox")) }
        return matches(fields: fields, terms: terms)
    }

    private static func matches(fields: [String], terms: [String]) -> Bool {
        return terms.allSatisfy { term in
            fields.contains { $0.range(of: term, options: searchOptions) != nil }
        }
    }

    package static func searchableFields(of comment: Comment, sessionName: String?) -> [String] {
        var fields = [comment.commentText, comment.source, comment.id.uuidString]
        if let reference = comment.type.displayText { fields.append(reference) }
        if let sessionName { fields.append(sessionName) }
        if let summary = comment.resolutionSummary { fields.append(summary) }
        if let web = comment.webContext {
            fields.append(contentsOf: [web.pageUrl, web.elementName, web.componentName, web.filePath].compactMap { $0 })
        }
        return fields
    }

    /// Ranges of `terms` inside `text`, for highlighting search hits.
    public static func matchRanges(of terms: [String], in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for term in terms where !term.isEmpty {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let found = text.range(of: term, options: searchOptions, range: searchStart..<text.endIndex) {
                ranges.append(found)
                searchStart = found.upperBound
            }
        }
        return ranges
    }

    /// Comments whose status falls in any selected bucket; an empty selection keeps all.
    public static func filtered(_ comments: [Comment], statuses: Set<CommentStatusFilter>) -> [Comment] {
        guard !statuses.isEmpty else { return comments }
        return comments.filter { comment in statuses.contains { $0.includes(comment.status) } }
    }

    /// Active work, then comments on hold, then resolved work; keep each part's order.
    public static func unresolvedFirst(_ comments: [Comment]) -> [Comment] {
        comments.filter { $0.status != .resolved && $0.status != .deferred }
            + comments.filter { $0.status == .deferred }
            + comments.filter { $0.status == .resolved }
    }

    /// Task list order: in progress, open, on hold, then resolved; keep each group's order.
    public static func taskOrder(_ comments: [Comment]) -> [Comment] {
        comments.filter { $0.status == .inProgress }
            + comments.filter { $0.status == .open }
            + comments.filter { $0.status == .deferred }
            + comments.filter { $0.status == .resolved }
            + comments.filter { $0.status == .reusable }
    }

    public static func sorted(_ comments: [Comment], newestFirst: Bool) -> [Comment] {
        comments.sorted { newestFirst ? $0.createdAt > $1.createdAt : $0.createdAt < $1.createdAt }
    }

    public static func counts(of comments: [Comment]) -> [CommentStatusFilter: Int] {
        var counts: [CommentStatusFilter: Int] = [:]
        for comment in comments {
            for filter in CommentStatusFilter.allCases where filter.includes(comment.status) {
                counts[filter, default: 0] += 1
            }
        }
        return counts
    }

    /// Sidebar counts follow the active list mode across all sessions:
    /// Snippets mode counts Snippets; Tasks mode counts retained non-snippet comments matching `statuses`.
    public static func countsBySession(
        of comments: [Comment],
        statuses: Set<CommentStatusFilter>,
        mode: CommentListMode = .tasks
    ) -> [UUID: Int] {
        let retained = comments.filter { !$0.isDeleted }
        let scoped: [Comment]
        switch mode {
        case .snippets:
            scoped = retained.filter { $0.status == .reusable }
        case .tasks:
            scoped = filtered(retained.filter { $0.status != .reusable }, statuses: statuses)
        }
        return scoped.reduce(into: [:]) { counts, comment in
            counts[comment.sessionID, default: 0] += 1
        }
    }

    /// Returns true when Snippets mode should yield back to Tasks because a new
    /// non-snippet comment appeared in the same session or a non-snippet comment
    /// was restored from History. Switching sessions keeps the current mode.
    public static func shouldReturnToTasks(
        mode: CommentListMode,
        previousSessionID: UUID?,
        currentSessionID: UUID?,
        previousCommentIDs: Set<UUID>,
        currentComments: [Comment],
        restoredCommentID: UUID? = nil
    ) -> Bool {
        guard mode == .snippets else { return false }
        if let restoredCommentID {
            guard let restored = currentComments.first(where: { $0.id == restoredCommentID }) else {
                return true
            }
            return restored.status != .reusable
        }
        guard let previousSessionID, previousSessionID == currentSessionID else { return false }
        return currentComments.contains { comment in
            !previousCommentIDs.contains(comment.id) && comment.status != .reusable
        }
    }

    /// Groups comments by session in the given session order, dropping empty groups.
    public static func grouped(_ comments: [Comment], sessions: [Session]) -> [CommentGroup] {
        let bySession = Dictionary(grouping: comments, by: \.sessionID)
        return sessions.compactMap { session in
            guard let members = bySession[session.id], !members.isEmpty else { return nil }
            return CommentGroup(session: session, comments: members)
        }
    }
}

public struct CommentGroup: Identifiable {
    public let session: Session
    public let comments: [Comment]
    public var id: UUID { session.id }
}
