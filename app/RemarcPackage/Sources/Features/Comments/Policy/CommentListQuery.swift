import CoreLocalization
import Foundation

/// Board display mode.
/// - `tasks`: Open | In Progress columns.
/// - `snippets`: On Hold | Snippets columns (rawValue kept as `"snippets"` for storage compatibility).
public enum CommentListMode: String, Sendable {
    case tasks, snippets
}

/// Column kinds shown in the two-column kanban board.
public enum BoardColumnKind: Hashable, Sendable {
    case open
    case inProgress
    case deferred
    case snippets

    public var title: String {
        switch self {
        case .open: return L10n.tr("Open")
        case .inProgress: return L10n.tr("In Progress")
        case .deferred: return L10n.tr("On Hold")
        case .snippets: return L10n.tr("Snippets")
        }
    }

    public var help: String {
        switch self {
        case .open: return L10n.tr("Comments nobody has started on")
        case .inProgress: return L10n.tr("Comments currently in development")
        case .deferred: return L10n.tr("Comments set aside and skipped when starting")
        case .snippets: return L10n.tr("Click Copy on a card to use it; its status stays the same")
        }
    }

    public var emptyText: String {
        switch self {
        case .open: return L10n.tr("No open comments")
        case .inProgress: return L10n.tr("No in-progress comments")
        case .deferred: return L10n.tr("No comments on hold")
        case .snippets: return L10n.tr("No snippets in this session")
        }
    }

    public var targetStatus: CommentStatus {
        switch self {
        case .open: return .open
        case .inProgress: return .inProgress
        case .deferred: return .deferred
        case .snippets: return .reusable
        }
    }

    public var iconName: String {
        targetStatus.iconName
    }
}

public enum BoardItem: Identifiable, Sendable {
    case card(Comment)
    case group(CardGroup, [Comment])

    public var id: String {
        switch self {
        case .card(let comment):
            return "card-\(comment.id.uuidString)"
        case .group(let group, _):
            return "group-\(group.id.uuidString)"
        }
    }

    public var comments: [Comment] {
        switch self {
        case .card(let comment):
            return [comment]
        case .group(_, let members):
            return members
        }
    }
}

public struct BoardColumn: Identifiable, Sendable {
    public let kind: BoardColumnKind
    public let items: [BoardItem]
    public let comments: [Comment]
    public var id: BoardColumnKind { kind }

    public init(kind: BoardColumnKind, items: [BoardItem]) {
        self.kind = kind
        self.items = items
        self.comments = items.flatMap(\.comments)
    }

    public init(kind: BoardColumnKind, comments: [Comment]) {
        self.kind = kind
        self.items = comments.map(BoardItem.card)
        self.comments = comments
    }
}

/// Pure list logic behind the comment panel: search matching, board column projection,
/// status counts, ordering and per-session grouping. Kept free of SwiftUI so it is testable.
public enum CommentListQuery {
    package static let searchOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    package static let commentDragPayloadPrefix = "remarc-comment:"
    package static let groupDragPayloadPrefix = "remarc-group:"

    package static func dragPayload(forCommentID id: UUID) -> String {
        "\(commentDragPayloadPrefix)\(id.uuidString)"
    }

    package static func commentID(fromDragPayload payload: String) -> UUID? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(commentDragPayloadPrefix) else { return nil }
        return UUID(uuidString: String(trimmed.dropFirst(commentDragPayloadPrefix.count)))
    }

    package static func groupDragPayload(groupID: UUID, status: CommentStatus) -> String {
        "\(groupDragPayloadPrefix)\(groupID.uuidString):\(status.rawValue)"
    }

    package static func groupDrag(fromPayload payload: String) -> (UUID, CommentStatus)? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(groupDragPayloadPrefix) else { return nil }
        let remainder = trimmed.dropFirst(groupDragPayloadPrefix.count)
        let parts = remainder.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let id = UUID(uuidString: String(parts[0])),
              let status = CommentStatus(rawValue: String(parts[1])) else {
            return nil
        }
        return (id, status)
    }

    public enum FocusDirection: Sendable {
        case up, down, left, right
    }

    /// Two columns for the active board mode, excluding deleted and resolved comments.
    public static func boardColumns(
        in comments: [Comment],
        groups: [CardGroup] = [],
        mode: CommentListMode,
        newestFirst: Bool
    ) -> [BoardColumn] {
        let retained = sorted(
            comments.filter { !$0.isDeleted && $0.status != .resolved },
            newestFirst: newestFirst
        )
        let activeGroupsByID = Dictionary(
            groups.filter { !$0.isDeleted }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let kinds: [BoardColumnKind] = mode == .tasks ? [.open, .inProgress] : [.deferred, .snippets]
        return kinds.map { kind in
            let columnComments = retained.filter { $0.status == kind.targetStatus }
            let items = boardItems(
                from: columnComments,
                activeGroupsByID: activeGroupsByID,
                newestFirst: newestFirst
            )
            return BoardColumn(kind: kind, items: items)
        }
    }

    private static func boardItems(
        from columnComments: [Comment],
        activeGroupsByID: [UUID: CardGroup],
        newestFirst: Bool
    ) -> [BoardItem] {
        var groupedMembers: [UUID: [Comment]] = [:]
        var ungroupedCards: [Comment] = []

        for comment in columnComments {
            if let groupID = comment.groupID,
               let group = activeGroupsByID[groupID],
               group.sessionID == comment.sessionID {
                groupedMembers[groupID, default: []].append(comment)
            } else {
                ungroupedCards.append(comment)
            }
        }

        var entries: [(date: Date, item: BoardItem)] = []
        entries.reserveCapacity(ungroupedCards.count + groupedMembers.count)

        for comment in ungroupedCards {
            entries.append((date: comment.createdAt, item: .card(comment)))
        }
        for (groupID, members) in groupedMembers {
            guard let group = activeGroupsByID[groupID], !members.isEmpty else { continue }
            let representativeDate: Date
            if newestFirst {
                representativeDate = members.map(\.createdAt).max() ?? members[0].createdAt
            } else {
                representativeDate = members.map(\.createdAt).min() ?? members[0].createdAt
            }
            entries.append((date: representativeDate, item: .group(group, members)))
        }

        entries.sort { lhs, rhs in
            if lhs.date != rhs.date {
                return newestFirst ? lhs.date > rhs.date : lhs.date < rhs.date
            }
            return lhs.item.id < rhs.item.id
        }
        return entries.map(\.item)
    }

    /// Moves keyboard focus across the two-column board.
    /// Up/down moves within the active column; left/right switches to the adjacent column
    /// at the same row index, clamped to the target column's last row.
    public static func nextFocusedCommentID(
        current: UUID?,
        direction: FocusDirection,
        columns: [BoardColumn]
    ) -> UUID? {
        if let current {
            for (colIndex, column) in columns.enumerated() {
                if let rowIndex = column.comments.firstIndex(where: { $0.id == current }) {
                    switch direction {
                    case .up:
                        let nextRow = max(0, rowIndex - 1)
                        return column.comments[nextRow].id
                    case .down:
                        let nextRow = min(column.comments.count - 1, rowIndex + 1)
                        return column.comments[nextRow].id
                    case .left:
                        let targetCol = colIndex - 1
                        guard columns.indices.contains(targetCol), !columns[targetCol].comments.isEmpty else {
                            return current
                        }
                        let clampedRow = min(rowIndex, columns[targetCol].comments.count - 1)
                        return columns[targetCol].comments[clampedRow].id
                    case .right:
                        let targetCol = colIndex + 1
                        guard columns.indices.contains(targetCol), !columns[targetCol].comments.isEmpty else {
                            return current
                        }
                        let clampedRow = min(rowIndex, columns[targetCol].comments.count - 1)
                        return columns[targetCol].comments[clampedRow].id
                    }
                }
            }
        }

        let nonEmptyColumns = columns.filter { !$0.comments.isEmpty }
        guard !nonEmptyColumns.isEmpty else { return nil }
        switch direction {
        case .down, .left:
            return nonEmptyColumns.first?.comments.first?.id
        case .up:
            return nonEmptyColumns.first?.comments.last?.id
        case .right:
            return nonEmptyColumns.last?.comments.first?.id
        }
    }

    /// The complete list after filtering, including cards outside the scroll viewport.
    /// Nonempty searches look across all statuses.
    public static func visibleComments(
        in comments: [Comment],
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
            return matched.filter { $0.status == .deferred || $0.status == .reusable }
        case .tasks:
            return matched.filter { $0.status == .open || $0.status == .inProgress }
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

    /// Active work, then comments on hold, then resolved work; keep each part's order.
    public static func unresolvedFirst(_ comments: [Comment]) -> [Comment] {
        comments.filter { $0.status != .resolved && $0.status != .deferred }
            + comments.filter { $0.status == .deferred }
            + comments.filter { $0.status == .resolved }
    }

    public static func sorted(_ comments: [Comment], newestFirst: Bool) -> [Comment] {
        comments.sorted { newestFirst ? $0.createdAt > $1.createdAt : $0.createdAt < $1.createdAt }
    }

    /// Per-session status bucket counts for retained (non-deleted) comments.
    /// Resolved comments are excluded.
    public struct SessionCounts: Equatable, Sendable {
        public var active: Int
        public var deferred: Int
        public var snippets: Int

        public init(active: Int = 0, deferred: Int = 0, snippets: Int = 0) {
            self.active = active
            self.deferred = deferred
            self.snippets = snippets
        }
    }

    /// Per-session counts across all non-deleted comments, independent of the active view mode.
    public static func sessionCounts(of comments: [Comment]) -> [UUID: SessionCounts] {
        var counts: [UUID: SessionCounts] = [:]
        for comment in comments where !comment.isDeleted {
            switch comment.status {
            case .open, .inProgress:
                counts[comment.sessionID, default: SessionCounts()].active += 1
            case .deferred:
                counts[comment.sessionID, default: SessionCounts()].deferred += 1
            case .reusable:
                counts[comment.sessionID, default: SessionCounts()].snippets += 1
            case .resolved:
                break
            }
        }
        return counts
    }

    /// Returns true when the On Hold / Snippets view should yield back to Tasks because
    /// a new Open or In Progress comment appeared in the same session or an Open/In Progress
    /// comment was restored from History. Switching sessions or restoring On Hold/Snippet items
    /// keeps the current view.
    public static func shouldReturnToTasks(
        mode: CommentListMode,
        previousSessionID: UUID?,
        currentSessionID: UUID?,
        previousCommentIDs: Set<UUID>,
        currentComments: [Comment],
        restoredCommentID: UUID? = nil
    ) -> Bool {
        guard mode == .snippets else { return false }
        let isTaskStatus: (CommentStatus) -> Bool = { $0 == .open || $0 == .inProgress }
        if let restoredCommentID {
            guard let restored = currentComments.first(where: { $0.id == restoredCommentID }) else {
                return true
            }
            return isTaskStatus(restored.status)
        }
        guard let previousSessionID, previousSessionID == currentSessionID else { return false }
        return currentComments.contains { comment in
            !previousCommentIDs.contains(comment.id) && isTaskStatus(comment.status)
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
