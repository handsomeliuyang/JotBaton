@testable import FeatureComments
@testable import RemarcFeature
import Foundation
import Testing

@Suite("Comment list filtering and search")
struct CommentListQueryTests {
    private func comment(
        _ text: String = "正文",
        title: String? = nil,
        quote: String? = nil,
        status: CommentStatus = .open,
        session: UUID = UUID(),
        createdAt: Date = Date()
    ) -> FeatureComments.Comment {
        FeatureComments.Comment(
            type: quote.map { .comment(text: $0) } ?? .quickNote,
            commentText: text, source: "Safari", appBundleID: nil,
            createdAt: createdAt, sessionID: session, status: status, customTitle: title
        )
    }

    @Test("The four unfinished status buckets are separate; completed work has no chip")
    func statusBuckets() {
        #expect(CommentStatusFilter.allCases.map(\.rawValue) == ["open", "handedOff", "inProgress", "deferred"])
        #expect(!CommentStatusFilter.inProgress.includes(.reusable))
        #expect(CommentStatusFilter.reusable.includes(.reusable))
        #expect(CommentStatusFilter.inProgress.includes(.inProgress))
        #expect(!CommentStatusFilter.open.includes(.reusable))
        for status in CommentStatus.allCases {
            #expect(CommentStatusFilter.allCases.filter { $0.includes(status) }.count == (status == .resolved ? 0 : 1))
        }
        let counts = CommentListQuery.counts(of: [
            comment(status: .open), comment(status: .reusable),
            comment(status: .inProgress), comment(status: .deferred), comment(status: .resolved),
        ])
        #expect(counts[.open] == 1)
        #expect(counts[.reusable] == 1)
        #expect(counts[.inProgress] == 1)
        #expect(counts[.deferred] == 1)
        #expect(counts.values.reduce(0, +) == 4)
    }

    @Test("Filter display order keeps task statuses without altering persisted enum order")
    func statusDisplayOrder() {
        let order = CommentStatusFilter.displayOrder
        #expect(order == [.open, .inProgress, .deferred])
        #expect(!order.contains(.reusable))
        #expect(CommentStatusFilter.allCases.map(\.rawValue) == ["open", "handedOff", "inProgress", "deferred"])
        #expect(CommentStatusFilter.taskDefault == [.open, .inProgress])
    }

    @Test("Task selection migrates legacy storage, drops Snippets, and never returns empty")
    func taskSelectionMigration() {
        #expect(CommentStatusFilter.taskSelection(from: "") == [.open, .inProgress])
        #expect(CommentStatusFilter.taskSelection(from: "handedOff") == [.open, .inProgress])
        #expect(CommentStatusFilter.taskSelection(from: "open,handedOff") == [.open])
        #expect(CommentStatusFilter.taskSelection(from: "deferred") == [.deferred])
        #expect(CommentStatusFilter.taskSelection(from: "resolved") == [.open, .inProgress])
    }

    @Test("Plain clicks solo and restore default; command clicks combine and fall back to default when emptied")
    func pressingStatusFilters() {
        let initial = CommentStatusFilter.taskDefault
        let soloOpen = CommentStatusFilter.pressing(.open, in: initial, additive: false)
        #expect(soloOpen == [.open])
        #expect(CommentStatusFilter.pressing(.open, in: soloOpen, additive: false) == initial)
        let soloDeferred = CommentStatusFilter.pressing(.deferred, in: soloOpen, additive: false)
        #expect(soloDeferred == [.deferred])
        #expect(CommentStatusFilter.pressing(.deferred, in: soloDeferred, additive: false) == initial)

        let combined = CommentStatusFilter.pressing(.deferred, in: initial, additive: true)
        #expect(combined == [.open, .inProgress, .deferred])
        let narrowed = CommentStatusFilter.pressing(.open, in: initial, additive: true)
        #expect(narrowed == [.inProgress])
        #expect(CommentStatusFilter.pressing(.inProgress, in: narrowed, additive: true) == initial)
    }

    @Test("Chips combine; selecting none shows every status")
    func multiSelectFilter() {
        let items = [comment("o", status: .open), comment("h", status: .reusable),
                     comment("p", status: .inProgress), comment("r", status: .resolved)]
        #expect(CommentListQuery.filtered(items, statuses: []).count == 4)
        #expect(CommentListQuery.filtered(items, statuses: [.open]).map(\.commentText) == ["o"])
        #expect(CommentListQuery.filtered(items, statuses: [.reusable]).map(\.commentText) == ["h"])
        #expect(CommentListQuery.filtered(items, statuses: [.open, .inProgress]).map(\.commentText) == ["o", "p"])
    }

    @Test("Visible scope covers the whole filtered list and preserves search and ordering behavior")
    func visibleScope() {
        let session = UUID()
        let items = (0..<40).map { index in
            comment("prompt \(index)", status: index.isMultiple(of: 2) ? .open : .reusable,
                    session: session, createdAt: Date(timeIntervalSince1970: Double(index)))
        }
        let visible = CommentListQuery.visibleComments(in: items, statuses: [.open], mode: .tasks, terms: [],
            sessionName: nil, newestFirst: true)
        #expect(visible.count == 20)
        #expect(visible.first?.commentText == "prompt 38")
        #expect(visible.last?.commentText == "prompt 0")
        #expect(visible.allSatisfy { $0.status == .open })
        #expect(CommentListQuery.visibleComments(in: items, statuses: [.inProgress], mode: .tasks, terms: [],
            sessionName: nil, newestFirst: true).isEmpty)
        let snippets = CommentListQuery.visibleComments(in: items, statuses: [.open], mode: .snippets, terms: [],
            sessionName: nil, newestFirst: true)
        #expect(snippets.count == 20)
        #expect(snippets.first?.commentText == "prompt 39")
        #expect(snippets.last?.commentText == "prompt 1")
        #expect(snippets.allSatisfy { $0.status == .reusable })
        // Searching still looks across all statuses in both modes, and its toolbar stays disabled in the view.
        let searchedFromTasks = CommentListQuery.visibleComments(in: items, statuses: [.open], mode: .tasks, terms: ["prompt 39"],
            sessionName: nil, newestFirst: true)
        #expect(searchedFromTasks.map(\.commentText) == ["prompt 39"])
        #expect(searchedFromTasks.first?.status == .reusable)
        let searchedFromSnippets = CommentListQuery.visibleComments(in: items, statuses: [.open], mode: .snippets, terms: ["prompt 38"],
            sessionName: nil, newestFirst: true)
        #expect(searchedFromSnippets.map(\.commentText) == ["prompt 38"])
        #expect(searchedFromSnippets.first?.status == .open)
        let allTasks = CommentListQuery.visibleComments(in: items, statuses: [], mode: .tasks, terms: [],
            sessionName: nil, newestFirst: false)
        #expect(allTasks.map(\.id) == items.filter { $0.status != .reusable }.map(\.id))
    }

    @Test("Tasks mode excludes Snippets, keeps Open and In Progress in time order, then On Hold and Resolved; Snippets mode shows only Snippets")
    func listModesAndTaskOrder() {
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
        ]
        let tasksNewest = CommentListQuery.visibleComments(
            in: items, statuses: [.open, .inProgress, .deferred], mode: .tasks,
            terms: [], sessionName: nil, newestFirst: true
        )
        #expect(tasksNewest.map(\.commentText) == ["p2", "o2", "p1", "o1", "d2", "d1"])
        let tasksOldest = CommentListQuery.visibleComments(
            in: items, statuses: [.open, .inProgress, .deferred], mode: .tasks,
            terms: [], sessionName: nil, newestFirst: false
        )
        #expect(tasksOldest.map(\.commentText) == ["o1", "p1", "o2", "p2", "d1", "d2"])
        let tasksIncludingResolved = CommentListQuery.visibleComments(
            in: items, statuses: [], mode: .tasks,
            terms: [], sessionName: nil, newestFirst: true
        )
        #expect(tasksIncludingResolved.map(\.commentText) == ["p2", "o2", "p1", "o1", "d2", "d1", "r1"])

        let snippetsNewest = CommentListQuery.visibleComments(
            in: items, statuses: [.open, .inProgress], mode: .snippets,
            terms: [], sessionName: nil, newestFirst: true
        )
        #expect(snippetsNewest.map(\.commentText) == ["s2", "s1"])
        let snippetsOldest = CommentListQuery.visibleComments(
            in: items, statuses: [.open, .inProgress], mode: .snippets,
            terms: [], sessionName: nil, newestFirst: false
        )
        #expect(snippetsOldest.map(\.commentText) == ["s1", "s2"])
    }

    @Test("Starting an open card keeps its position in the task list")
    func startingCardKeepsPosition() {
        var items = [
            comment("d1", status: .deferred, createdAt: Date(timeIntervalSince1970: 1)),
            comment("s1", status: .reusable, createdAt: Date(timeIntervalSince1970: 2)),
            comment("o1", status: .open, createdAt: Date(timeIntervalSince1970: 3)),
            comment("p1", status: .inProgress, createdAt: Date(timeIntervalSince1970: 4)),
            comment("r1", status: .resolved, createdAt: Date(timeIntervalSince1970: 5)),
            comment("o2", status: .open, createdAt: Date(timeIntervalSince1970: 6)),
            comment("p2", status: .inProgress, createdAt: Date(timeIntervalSince1970: 7)),
            comment("d2", status: .deferred, createdAt: Date(timeIntervalSince1970: 8)),
            comment("s2", status: .reusable, createdAt: Date(timeIntervalSince1970: 9)),
        ]

        let beforeNewest = CommentListQuery.visibleComments(
            in: items, statuses: CommentStatusFilter.taskDefault, mode: .tasks,
            terms: [], sessionName: nil, newestFirst: true
        ).map(\.id)
        let beforeOldest = CommentListQuery.visibleComments(
            in: items, statuses: CommentStatusFilter.taskDefault, mode: .tasks,
            terms: [], sessionName: nil, newestFirst: false
        ).map(\.id)

        items[2].status = .inProgress

        let afterNewest = CommentListQuery.visibleComments(
            in: items, statuses: CommentStatusFilter.taskDefault, mode: .tasks,
            terms: [], sessionName: nil, newestFirst: true
        ).map(\.id)
        let afterOldest = CommentListQuery.visibleComments(
            in: items, statuses: CommentStatusFilter.taskDefault, mode: .tasks,
            terms: [], sessionName: nil, newestFirst: false
        ).map(\.id)

        #expect(afterNewest == beforeNewest)
        #expect(afterOldest == beforeOldest)
    }

    @Test("Each session count follows the active mode and selected chips, excluding deleted comments")
    func sidebarStatusCounts() {
        let a = UUID(), b = UUID(), empty = UUID()
        var deleted = comment(status: .open, session: a)
        deleted.isDeleted = true
        var deletedSnippet = comment(status: .reusable, session: b)
        deletedSnippet.isDeleted = true
        let items = [comment(status: .open, session: a), comment(status: .reusable, session: a),
                     comment(status: .inProgress, session: a), comment(status: .resolved, session: a),
                     comment(status: .resolved, session: b), deleted, deletedSnippet]
        let allTasks = CommentListQuery.countsBySession(of: items, statuses: [], mode: .tasks)
        #expect(allTasks[a] == 3)
        #expect(allTasks[b] == 1)
        #expect(allTasks[empty, default: 0] == 0)
        let progress = CommentListQuery.countsBySession(of: items, statuses: [.inProgress], mode: .tasks)
        #expect(progress[a] == 1)
        #expect(progress[b, default: 0] == 0)
        #expect(CommentListQuery.countsBySession(of: items, statuses: [.open, .inProgress], mode: .tasks)[a] == 2)
        let snippets = CommentListQuery.countsBySession(of: items, statuses: [.open, .inProgress], mode: .snippets)
        #expect(snippets[a] == 1)
        #expect(snippets[b, default: 0] == 0)
    }

    @Test("Status edits and session moves update counts using the same rule as the header")
    func sidebarCountsAfterEdits() {
        let a = UUID(), b = UUID()
        var items = [comment(status: .open, session: a), comment(status: .inProgress, session: a),
                     comment(status: .reusable, session: a)]
        items[0].status = .inProgress
        #expect(CommentListQuery.countsBySession(of: items, statuses: [.open], mode: .tasks)[a, default: 0] == 0)
        #expect(CommentListQuery.countsBySession(of: items, statuses: [.inProgress], mode: .tasks)[a] == 2)
        items[1].status = .resolved
        items[1].sessionID = b
        for session in [a, b] {
            let scoped = items.filter { $0.sessionID == session }
            let header = CommentListQuery.counts(of: scoped)
            for filter in CommentStatusFilter.displayOrder {
                let sidebar = CommentListQuery.countsBySession(of: items, statuses: [filter], mode: .tasks)
                #expect(sidebar[session, default: 0] == header[filter, default: 0])
            }
            let sidebarSnippets = CommentListQuery.countsBySession(of: items, statuses: [.open, .inProgress], mode: .snippets)
            #expect(sidebarSnippets[session, default: 0] == header[.reusable, default: 0])
        }
    }

    @Test("Selection round-trips through storage and ignores retired values")
    func selectionStorage() {
        let value = CommentStatusFilter.storageValue(of: [.reusable, .open])
        #expect(value == "open,handedOff")
        #expect(CommentStatusFilter.selection(from: value) == [.open, .reusable])
        #expect(CommentStatusFilter.selection(from: "resolved").isEmpty)
        #expect(CommentStatusFilter.selection(from: "resolved,open") == [.open])
        #expect(CommentStatusFilter.selection(from: "outstanding,inProgress") == [.inProgress])
        #expect(CommentStatusFilter.selection(from: "").isEmpty)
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
        #expect(CommentListQuery.filtered(items, statuses: [.open]).map(\.commentText) == ["o1"])
        #expect(CommentListQuery.filtered(items, statuses: [.deferred]).map(\.commentText) == ["d1", "d2"])
        #expect(CommentStatusFilter.selection(from: CommentStatusFilter.storageValue(of: [.deferred])) == [.deferred])
        #expect(CommentListQuery.countsBySession(of: items, statuses: [.deferred], mode: .tasks)[items[0].sessionID] == 1)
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

    @Test("Snippets mode returns to Tasks on new non-snippet comments or restored items, but stays on session switches")
    func shouldReturnToTasksFromSnippetsMode() {
        let sessionA = UUID(), sessionB = UUID()
        let existingSnippet = comment("s1", status: .reusable, session: sessionA)
        let newTask = comment("o1", status: .open, session: sessionA)
        let newSnippet = comment("s2", status: .reusable, session: sessionA)
        let otherSessionTask = comment("b1", status: .open, session: sessionB)

        // New non-snippet comment in the same session switches back to Tasks.
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newTask]
        ))

        // New snippet in the same session stays in Snippets mode.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newSnippet]
        ))

        // Deleting or keeping the same IDs stays in Snippets mode.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id, newTask.id],
            currentComments: [existingSnippet]
        ))

        // Switching sessions keeps Snippets mode even when the target session has tasks.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionB,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [otherSessionTask]
        ))

        // Initial load without a previous session stays in Snippets mode.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: nil,
            currentSessionID: sessionA,
            previousCommentIDs: [],
            currentComments: [newTask]
        ))

        // Restoring a non-snippet comment from History switches back to Tasks.
        #expect(CommentListQuery.shouldReturnToTasks(
            mode: .snippets,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newTask],
            restoredCommentID: newTask.id
        ))

        // Restoring a snippet from History stays in Snippets mode so it remains visible.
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
            restoredCommentID: newTask.id
        ))

        // Already in Tasks mode is always a no-op.
        #expect(!CommentListQuery.shouldReturnToTasks(
            mode: .tasks,
            previousSessionID: sessionA,
            currentSessionID: sessionA,
            previousCommentIDs: [existingSnippet.id],
            currentComments: [existingSnippet, newTask],
            restoredCommentID: newTask.id
        ))
    }

    @Test("Sorting honours the newest-first toggle")
    func sorting() {
        let older = comment("old", createdAt: Date(timeIntervalSince1970: 1))
        let newer = comment("new", createdAt: Date(timeIntervalSince1970: 2))
        #expect(CommentListQuery.sorted([older, newer], newestFirst: true).map(\.commentText) == ["new", "old"])
        #expect(CommentListQuery.sorted([newer, older], newestFirst: false).map(\.commentText) == ["old", "new"])
    }
}
