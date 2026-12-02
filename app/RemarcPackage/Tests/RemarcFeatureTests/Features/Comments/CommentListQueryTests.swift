@testable import FeatureComments
@testable import RemarcFeature
import Foundation
import Testing

@Suite("Comment list board columns, counts, and search")
struct CommentListQueryTests {
    private func comment(
        _ text: String = "正文",
        title: String? = nil,
        quote: String? = nil,
        status: CommentStatus = .open,
        session: UUID = UUID(),
        createdAt: Date = Date(),
        isDeleted: Bool = false
    ) -> FeatureComments.Comment {
        FeatureComments.Comment(
            type: quote.map { .comment(text: $0) } ?? .quickNote,
            commentText: text, source: "Safari", appBundleID: nil,
            createdAt: createdAt, sessionID: session, isDeleted: isDeleted,
            status: status, customTitle: title
        )
    }

    @Test("Board columns project Tasks as Open|In Progress and Snippets as On Hold|Snippets, excluding resolved and deleted")
    func boardColumnProjection() {
        let items = [
            comment("d1", status: .deferred, createdAt: Date(timeIntervalSince1970: 1)),
            comment("s1", status: .reusable, createdAt: Date(timeIntervalSince1970: 2)),
            comment("o1", status: .open, createdAt: Date(timeIntervalSince1970: 3)),
            comment("p1", status: .inProgress, createdAt: Date(timeIntervalSince1970: 4)),
            comment("r1", status: .resolved, createdAt: Date(timeIntervalSince1970: 5)),
            comment("o2", status: .open, createdAt: Date(timeIntervalSince1970: 6)),
            comment("p2", status: .inProgress, createdAt: Date(timeIntervalSince1970: 7)),
            comment("d2", status: .deferred, createdAt: Date(timeIntervalSince1970: 8)),
            comment("s2", status: .reusable, createdAt: Date(timeIntervalSince1970: 9)),
            comment("del-open", status: .open, createdAt: Date(timeIntervalSince1970: 10), isDeleted: true),
            comment("del-snip", status: .reusable, createdAt: Date(timeIntervalSince1970: 11), isDeleted: true),
        ]

        let tasksNewest = CommentListQuery.boardColumns(in: items, mode: .tasks, newestFirst: true)
        #expect(tasksNewest.map(\.kind) == [.open, .inProgress])
        #expect(tasksNewest[0].comments.map(\.commentText) == ["o2", "o1"])
        #expect(tasksNewest[1].comments.map(\.commentText) == ["p2", "p1"])

        let tasksOldest = CommentListQuery.boardColumns(in: items, mode: .tasks, newestFirst: false)
        #expect(tasksOldest[0].comments.map(\.commentText) == ["o1", "o2"])
        #expect(tasksOldest[1].comments.map(\.commentText) == ["p1", "p2"])

        let secondaryNewest = CommentListQuery.boardColumns(in: items, mode: .snippets, newestFirst: true)
        #expect(secondaryNewest.map(\.kind) == [.deferred, .snippets])
        #expect(secondaryNewest[0].comments.map(\.commentText) == ["d2", "d1"])
        #expect(secondaryNewest[1].comments.map(\.commentText) == ["s2", "s1"])

        let secondaryOldest = CommentListQuery.boardColumns(in: items, mode: .snippets, newestFirst: false)
        #expect(secondaryOldest[0].comments.map(\.commentText) == ["d1", "d2"])
        #expect(secondaryOldest[1].comments.map(\.commentText) == ["s1", "s2"])
    }

    @Test("BoardColumnKind maps target statuses, icons, titles, and non-empty help/empty strings")
    func boardColumnMetadata() {
        #expect(BoardColumnKind.open.targetStatus == .open)
        #expect(BoardColumnKind.inProgress.targetStatus == .inProgress)
        #expect(BoardColumnKind.deferred.targetStatus == .deferred)
        #expect(BoardColumnKind.snippets.targetStatus == .reusable)
        #expect(BoardColumnKind.open.iconName == CommentStatus.open.iconName)
        #expect(BoardColumnKind.inProgress.iconName == CommentStatus.inProgress.iconName)
        #expect(BoardColumnKind.deferred.iconName == CommentStatus.deferred.iconName)
        #expect(BoardColumnKind.snippets.iconName == CommentStatus.reusable.iconName)
        for kind in [BoardColumnKind.open, .inProgress, .deferred, .snippets] {
            #expect(!kind.title.isEmpty)
            #expect(!kind.help.isEmpty)
            #expect(!kind.emptyText.isEmpty)
        }
        #expect(CommentListMode.tasks.rawValue == "tasks")
        #expect(CommentListMode.snippets.rawValue == "snippets")
    }

    @Test("Keyboard focus moves within a column on up/down and switches columns on left/right with clamping")
    func boardKeyboardFocusNavigation() {
        let o1 = comment("o1", status: .open)
        let o2 = comment("o2", status: .open)
        let o3 = comment("o3", status: .open)
        let p1 = comment("p1", status: .inProgress)
        let columns = [
            BoardColumn(kind: .open, comments: [o1, o2, o3]),
            BoardColumn(kind: .inProgress, comments: [p1]),
        ]

        // Initial down starts at top of first column.
        #expect(CommentListQuery.nextFocusedCommentID(current: nil, direction: .down, columns: columns) == o1.id)
        // Down/up clamp inside column.
        #expect(CommentListQuery.nextFocusedCommentID(current: o1.id, direction: .up, columns: columns) == o1.id)
        #expect(CommentListQuery.nextFocusedCommentID(current: o1.id, direction: .down, columns: columns) == o2.id)
        #expect(CommentListQuery.nextFocusedCommentID(current: o3.id, direction: .down, columns: columns) == o3.id)
        // Right from row 2 clamps to row 0 (last row) of shorter adjacent column.
        #expect(CommentListQuery.nextFocusedCommentID(current: o3.id, direction: .right, columns: columns) == p1.id)
        // Right at rightmost column stays put.
        #expect(CommentListQuery.nextFocusedCommentID(current: p1.id, direction: .right, columns: columns) == p1.id)
        // Left from row 0 moves to row 0 of left column.
        #expect(CommentListQuery.nextFocusedCommentID(current: p1.id, direction: .left, columns: columns) == o1.id)

        // Switching into an empty adjacent column keeps current focus.
        let oneEmpty = [
            BoardColumn(kind: .open, comments: [o1, o2]),
            BoardColumn(kind: .inProgress, comments: []),
        ]
        #expect(CommentListQuery.nextFocusedCommentID(current: o2.id, direction: .right, columns: oneEmpty) == o2.id)

        // All columns empty returns nil.
        let bothEmpty = [
            BoardColumn(kind: .open, comments: []),
            BoardColumn(kind: .inProgress, comments: []),
        ]
        #expect(CommentListQuery.nextFocusedCommentID(current: nil, direction: .down, columns: bothEmpty) == nil)
    }

    @Test("Visible scope covers the whole filtered list and searches across all statuses")
    func visibleScope() {
        let session = UUID()
        let items = (0..<40).map { index in
            comment("prompt \(index)", status: index.isMultiple(of: 2) ? .open : .reusable,
                    session: session, createdAt: Date(timeIntervalSince1970: Double(index)))
        }
        let visible = CommentListQuery.visibleComments(in: items, mode: .tasks, terms: [],
            sessionName: nil, newestFirst: true)
        #expect(visible.count == 20)
        #expect(visible.first?.commentText == "prompt 38")
        #expect(visible.last?.commentText == "prompt 0")
        #expect(visible.allSatisfy { $0.status == .open || $0.status == .inProgress })

        let secondary = CommentListQuery.visibleComments(in: items, mode: .snippets, terms: [],
            sessionName: nil, newestFirst: true)
        #expect(secondary.count == 20)
        #expect(secondary.first?.commentText == "prompt 39")
        #expect(secondary.last?.commentText == "prompt 1")
        #expect(secondary.allSatisfy { $0.status == .deferred || $0.status == .reusable })

        // Searching looks across all statuses in both modes.
        let searchedFromTasks = CommentListQuery.visibleComments(in: items, mode: .tasks, terms: ["prompt 39"],
            sessionName: nil, newestFirst: true)
        #expect(searchedFromTasks.map(\.commentText) == ["prompt 39"])
        #expect(searchedFromTasks.first?.status == .reusable)
        let searchedFromSnippets = CommentListQuery.visibleComments(in: items, mode: .snippets, terms: ["prompt 38"],
            sessionName: nil, newestFirst: true)
        #expect(searchedFromSnippets.map(\.commentText) == ["prompt 38"])
        #expect(searchedFromSnippets.first?.status == .open)
    }

    @Test("Session counts separate active, deferred, and snippet buckets while excluding deleted and resolved comments")
    func sidebarStatusCounts() {
        let a = UUID(), b = UUID(), empty = UUID()
        let deletedOpen = comment(status: .open, session: a, isDeleted: true)
        let deletedDeferred = comment(status: .deferred, session: a, isDeleted: true)
        let deletedSnippet = comment(status: .reusable, session: b, isDeleted: true)
        let items = [
            comment(status: .open, session: a),
            comment(status: .inProgress, session: a),
            comment(status: .deferred, session: a),
            comment(status: .reusable, session: a),
            comment(status: .resolved, session: a),
            comment(status: .resolved, session: b),
            deletedOpen,
            deletedDeferred,
            deletedSnippet,
        ]
        let counts = CommentListQuery.sessionCounts(of: items)
        #expect(counts[a] == CommentListQuery.SessionCounts(active: 2, deferred: 1, snippets: 1))
        #expect(counts[b] == nil)
        #expect(counts[empty] == nil)
    }

    @Test("Status edits and session moves update sessionCounts accurately")
    func sidebarCountsAfterEdits() {
        let a = UUID(), b = UUID()
        var items = [
            comment(status: .open, session: a),
            comment(status: .inProgress, session: a),
            comment(status: .reusable, session: a),
        ]
        items[0].status = .deferred
        #expect(CommentListQuery.sessionCounts(of: items)[a] == CommentListQuery.SessionCounts(active: 1, deferred: 1, snippets: 1))

        items[1].status = .resolved
        items[1].sessionID = b
        items[2].sessionID = b
        #expect(CommentListQuery.sessionCounts(of: items)[a] == CommentListQuery.SessionCounts(active: 0, deferred: 1, snippets: 0))
        #expect(CommentListQuery.sessionCounts(of: items)[b] == CommentListQuery.SessionCounts(active: 0, deferred: 0, snippets: 1))
    }

    @Test("Resolved comments sink below outstanding ones, order kept within each")
    func unresolvedFirst() {
        let items = [comment("r1", status: .resolved), comment("o1"), comment("r2", status: .resolved),
                     comment("p1", status: .inProgress)]
        #expect(CommentListQuery.unresolvedFirst(items).map(\.commentText) == ["o1", "p1", "r1", "r2"])
    }

    @Test("On-hold work follows active work and precedes completed work in either time order; reopening restores its place")
    func deferredOrderingAndRecovery() {
        var items = [comment("d1", status: .deferred, createdAt: Date(timeIntervalSince1970: 1)),
                     comment("r1", status: .resolved, createdAt: Date(timeIntervalSince1970: 2)),
                     comment("o1", createdAt: Date(timeIntervalSince1970: 3)),
                     comment("d2", status: .deferred, createdAt: Date(timeIntervalSince1970: 4)),
                     comment("p1", status: .inProgress, createdAt: Date(timeIntervalSince1970: 5))]
        for newestFirst in [false, true] {
            let sorted = CommentListQuery.sorted(items, newestFirst: newestFirst)
            #expect(CommentListQuery.unresolvedFirst(sorted).map(\.commentText) ==
                    (newestFirst ? ["p1", "o1", "d2", "d1", "r1"] : ["o1", "p1", "d1", "d2", "r1"]))
        }
        #expect(CommentListQuery.sessionCounts(of: items)[items[0].sessionID]?.deferred == 1)
        items[0].status = .open
        #expect(CommentListQuery.unresolvedFirst(items).map(\.commentText) == ["d1", "o1", "p1", "d2", "r1"])
    }

    @Test("Retired titles do not produce invisible search matches")
    func retiredTitleIsNotSearchable() {
        let item = comment("无关正文", title: "PromptSite的web站点可以独立git仓库")
        #expect(!CommentListQuery.matches(item, terms: ["独立git"], sessionName: nil))
        #expect(!CommentListQuery.matches(item, terms: ["promptsite"], sessionName: nil))
    }

    @Test("Every term must match, across any field")
    func termsAreAnded() {
        let item = comment("agentmesh 新能力", quote: "POST /api/project-applications")
        let terms = CommentListQuery.searchTerms(from: "  AgentMesh   project-applications ")
        #expect(terms == ["AgentMesh", "project-applications"])
        #expect(CommentListQuery.matches(item, terms: terms, sessionName: nil))
        #expect(!CommentListQuery.matches(item, terms: ["agentmesh", "不存在"], sessionName: nil))
        #expect(CommentListQuery.matches(item, terms: ["agentmesh", "PromptSite"], sessionName: "PromptSite"))
        #expect(CommentListQuery.matches(item, terms: [item.shortID], sessionName: nil))
    }

    @Test("Session search uses the same multi-term and Unicode matching as content")
    func sessionSearchTerms() {
        let session = Session(name: "Café ＪｏｔBaton 项目")
        let terms = CommentListQuery.searchTerms(from: "  CAFE\tJotBaton\n项目 ")
        #expect(CommentListQuery.matches(session, terms: terms))
        #expect(!CommentListQuery.matches(session, terms: terms + ["不存在"]))
        #expect(CommentListQuery.matches(session, terms: CommentListQuery.searchTerms(from: " \t\n ")))
        #expect(CommentListQuery.matches(session, terms: ["项目", String(session.id.uuidString.prefix(8)).lowercased()]))
        #expect(!CommentListQuery.matches(Session(name: "Other"), terms: terms))
    }

    @Test("Highlight ranges find every case-insensitive occurrence")
    func highlightRanges() {
        let text = "Git 仓库和 git 分支"
        let ranges = CommentListQuery.matchRanges(of: ["git"], in: text)
        #expect(ranges.map { String(text[$0]) } == ["Git", "git"])
    }

    @Test("Groups follow session order and skip sessions without comments")
    func grouping() {
        let a = Session(name: "A"), b = Session(name: "B"), c = Session(name: "C")
        let items = [comment(session: c.id), comment(session: a.id), comment(session: c.id)]
        let groups = CommentListQuery.grouped(items, sessions: [a, b, c])
        #expect(groups.map(\.session.name) == ["A", "C"])
        #expect(groups.last?.comments.count == 2)
    }

    @Test("Secondary view returns to Tasks only for Open or In Progress additions/restores, staying for On Hold and Snippets")
    func shouldReturnToTasksFromSnippetsMode() {
        let sessionA = UUID(), sessionB = UUID()
        let existingSnippet = comment("s1", status: .reusable, session: sessionA)
        let newOpen = comment("o1", status: .open, session: sessionA)
        let newInProgress = comment("p1", status: .inProgress, session: sessionA)
        let newDeferred = comment("d1", status: .deferred, session: sessionA)
        let newSnippet = comment("s2", status: .reusable, session: sessionA)
        let otherSessionTask = comment("b1", status: .open, session: sessionB)

        // New Open or In Progress comment in the same session switches back to Tasks.
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newOpen]
        ))
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newInProgress]
        ))

        // New On Hold or Snippet comment in the same session stays in secondary view.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newDeferred]
        ))
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newSnippet]
        ))

        // Deleting or keeping the same IDs stays in secondary view.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id, newOpen.id],
            currentComments: [existingSnippet]
        ))

        // Switching sessions keeps secondary view even when the target session has tasks.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionB,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [otherSessionTask]
        ))

        // Initial load without a previous session stays in secondary view.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: nil,
            currentSessionID: sessionA,
            previousCommentIDs: [],
            currentComments: [newOpen]
        ))

        // Restoring Open or In Progress from History switches back to Tasks.
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newOpen],
            restoredCommentID: newOpen.id
        ))
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newInProgress],
            restoredCommentID: newInProgress.id
        ))

        // Restoring On Hold or Snippet from History stays in secondary view so it remains visible.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newDeferred],
            restoredCommentID: newDeferred.id
        ))
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newSnippet],
            restoredCommentID: newSnippet.id
        ))

        // If a restored comment ID is not yet found in currentComments, fall back to Tasks.
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet],
            restoredCommentID: newOpen.id
        ))

        // Already in Tasks mode is always a no-op.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .tasks,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newOpen],
            restoredCommentID: newOpen.id
        ))
    }

    @Test("Sorting honours the newest-first toggle")
    func sorting() {
        let older = comment("old", createdAt: Date(timeIntervalSince1970: 1))
        let newer = comment("new", createdAt: Date(timeIntervalSince1970: 2))
        #expect(CommentListQuery.sorted([older, newer], newestFirst: true).map(\.commentText) == ["new", "old"])
        #expect(CommentListQuery.sorted([newer, older], newestFirst: false).map(\.commentText) == ["old", "new"])
    }

    @Test("Comment drag payload accepts only remarc-comment prefix with valid UUID")
    func commentDragPayloadParsing() {
        let id = UUID()
        let payload = CommentListQuery.dragPayload(forCommentID: id)
        #expect(payload == "remarc-comment:\(id.uuidString)")
        #expect(CommentListQuery.commentID(fromDragPayload: payload) == id)
        #expect(CommentListQuery.commentID(fromDragPayload: "remarc-session:\(id.uuidString)") == nil)
        #expect(CommentListQuery.commentID(fromDragPayload: id.uuidString) == nil)
        #expect(CommentListQuery.commentID(fromDragPayload: "remarc-comment:invalid") == nil)
    }
}
