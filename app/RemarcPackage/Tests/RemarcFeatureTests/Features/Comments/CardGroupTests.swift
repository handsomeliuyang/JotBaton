@testable import FeatureComments
@testable import RemarcFeature
import Foundation
import Testing

private typealias AppComment = FeatureComments.Comment

@Suite("Card groups model, policy, and merge")
struct CardGroupTests {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeComment(
        _ text: String = "Note",
        sessionID: UUID,
        status: CommentStatus = .open,
        createdAt: Date? = nil,
        isDeleted: Bool = false,
        groupID: UUID? = nil
    ) -> AppComment {
        let time = createdAt ?? t0
        return AppComment(
            type: .quickNote,
            commentText: text,
            source: "Test",
            appBundleID: nil,
            createdAt: time,
            updatedAt: time,
            sessionID: sessionID,
            isDeleted: isDeleted,
            status: status,
            groupID: groupID
        )
    }

    // MARK: - 4.1 Model & Backward Compatibility

    @Test("Legacy JSON without cardGroups or groupID round-trips identically with no new keys")
    func legacyJSONRoundTripUnchanged() throws {
        let sessionID = UUID(uuidString: "9C4F8D7E-1A2B-3C4D-5E6F-708192A3B4C5")!
        let commentID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let legacyJSON = """
        {
          "sessions": [{
            "id": "\(sessionID.uuidString)",
            "name": "Inbox",
            "createdAt": 800000000,
            "isDeleted": false,
            "isAutoDismissed": false,
            "origin": "manual"
          }],
          "comments": [{
            "id": "\(commentID.uuidString)",
            "type": { "quickNote": {} },
            "commentText": "Legacy note",
            "source": "Test",
            "createdAt": 800000050,
            "updatedAt": 800000050,
            "sessionID": "\(sessionID.uuidString)",
            "isDeleted": false,
            "status": "open",
            "attachments": []
          }],
          "activeSessionID": "\(sessionID.uuidString)",
          "totalCommentsCreated": 1
        }
        """
        let inputData = Data(legacyJSON.utf8)
        let beforeObj = try #require(try JSONSerialization.jsonObject(with: inputData) as? NSDictionary)

        let decoded = try JSONDecoder().decode(AppState.self, from: inputData)
        #expect(decoded.cardGroups.isEmpty)
        #expect(decoded.comments.first?.groupID == nil)

        let reencoded = try JSONEncoder().encode(decoded)
        let afterObj = try #require(try JSONSerialization.jsonObject(with: reencoded) as? NSDictionary)
        #expect(afterObj == beforeObj)
        #expect(afterObj["cardGroups"] == nil)
        let encodedComments = try #require(afterObj["comments"] as? [[String: Any]])
        #expect(encodedComments.first?["groupID"] == nil)

        // Also check the shared fixture omits cardGroups and groupID on re-encode.
        let fixtureURL = try #require(
            Bundle.module.url(forResource: "comments.sample", withExtension: "json", subdirectory: "Fixtures")
        )
        let fixtureState = try JSONDecoder().decode(AppState.self, from: try Data(contentsOf: fixtureURL))
        let fixtureEncoded = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(fixtureState)) as? [String: Any]
        #expect(fixtureEncoded?["cardGroups"] == nil)
        let fixtureComments = try #require(fixtureEncoded?["comments"] as? [[String: Any]])
        #expect(fixtureComments.allSatisfy { $0["groupID"] == nil })
    }

    @Test("groupID and cardGroups round-trip losslessly")
    func cardGroupsAndGroupIDRoundTrip() throws {
        let session = Session(name: "Work")
        let group = CardGroup(sessionID: session.id, name: "Launch", createdAt: t0, updatedAt: t0)
        let c1 = makeComment("First", sessionID: session.id, groupID: group.id)
        let c2 = makeComment("Second", sessionID: session.id, groupID: nil)
        let state = AppState(
            sessions: [session],
            comments: [c1, c2],
            activeSessionID: session.id,
            totalCommentsCreated: 2,
            cardGroups: [group]
        )

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(AppState.self, from: encoded)
        #expect(decoded == state)
        #expect(decoded.cardGroups == [group])
        #expect(decoded.comments[0].groupID == group.id)
        #expect(decoded.comments[1].groupID == nil)
    }

    // MARK: - 4.2 CardGroupPolicy

    @Test("createGroup assigns members in the same session and allows duplicate group names")
    func createGroupAllowsDuplicateNames() {
        let session = Session(name: "Work")
        let otherSession = Session(name: "Other")
        let c1 = makeComment("A", sessionID: session.id)
        let c2 = makeComment("B", sessionID: session.id)
        let c3 = makeComment("C", sessionID: session.id)
        let c4 = makeComment("D", sessionID: session.id)
        let foreign = makeComment("Foreign", sessionID: otherSession.id)
        var state = AppState(sessions: [session, otherSession], comments: [c1, c2, c3, c4, foreign])

        let g1 = CardGroupPolicy.createGroup(
            named: "  Header  ",
            in: session.id,
            with: [c1.id, c2.id, foreign.id],
            state: &state,
            now: t0.addingTimeInterval(10)
        )
        let g2 = CardGroupPolicy.createGroup(
            named: "Header",
            in: session.id,
            with: [c3.id, c4.id],
            state: &state,
            now: t0.addingTimeInterval(20)
        )

        #expect(g1.id != g2.id)
        #expect(g1.name == "Header" && g2.name == "Header")
        #expect(g1.sessionID == session.id && g2.sessionID == session.id)
        #expect(CardGroupPolicy.members(of: g1.id, in: state).map(\.id) == [c1.id, c2.id])
        #expect(CardGroupPolicy.members(of: g2.id, in: state).map(\.id) == [c3.id, c4.id])
        // Foreign comment from another session is ignored.
        #expect(state.comments.first { $0.id == foreign.id }?.groupID == nil)
    }

    @Test("add detaches from previous group and auto-dissolves it when 1 member remains (R3)")
    func addFromAnotherGroupAppliesR3() {
        let session = Session(name: "Work")
        let c1 = makeComment("1", sessionID: session.id)
        let c2 = makeComment("2", sessionID: session.id)
        let c3 = makeComment("3", sessionID: session.id)
        let c4 = makeComment("4", sessionID: session.id)
        var state = AppState(sessions: [session], comments: [c1, c2, c3, c4])

        let g1 = CardGroupPolicy.createGroup(named: "G1", in: session.id, with: [c1.id, c2.id], state: &state, now: t0)
        let g2 = CardGroupPolicy.createGroup(named: "G2", in: session.id, with: [c3.id, c4.id], state: &state, now: t0)

        let t1 = t0.addingTimeInterval(30)
        CardGroupPolicy.add([c2.id], to: g2.id, state: &state, now: t1)

        // c2 is now in g2.
        #expect(state.comments.first { $0.id == c2.id }?.groupID == g2.id)
        // g1 had only c1 left, so g1 auto-dissolved and c1's groupID is cleared.
        #expect(state.cardGroups.first { $0.id == g1.id }?.isDeleted == true)
        #expect(state.cardGroups.first { $0.id == g1.id }?.deletedAt == t1)
        #expect(state.comments.first { $0.id == c1.id }?.groupID == nil)
        #expect(CardGroupPolicy.members(of: g2.id, in: state).count == 3)
    }

    @Test("remove dissolves at 1 remaining member, keeps at 2, and counts resolved members as live (R3)")
    func removeThresholdsAndResolvedMembers() {
        let session = Session(name: "Work")
        let c1 = makeComment("1", sessionID: session.id, status: .open)
        let c2 = makeComment("2", sessionID: session.id, status: .open)
        let c3 = makeComment("3", sessionID: session.id, status: .resolved)
        var state = AppState(sessions: [session], comments: [c1, c2, c3])

        let g = CardGroupPolicy.createGroup(named: "G", in: session.id, with: [c1.id, c2.id, c3.id], state: &state, now: t0)

        // Removing c1 leaves c2 (open) + c3 (resolved) = 2 live members -> does NOT dissolve.
        CardGroupPolicy.remove([c1.id], state: &state, now: t0.addingTimeInterval(10))
        #expect(state.cardGroups.first { $0.id == g.id }?.isDeleted == false)
        #expect(state.comments.first { $0.id == c1.id }?.groupID == nil)
        #expect(state.comments.first { $0.id == c2.id }?.groupID == g.id)
        #expect(state.comments.first { $0.id == c3.id }?.groupID == g.id)

        // Removing c2 leaves only c3 (1 live member) -> dissolves and clears c3's groupID.
        let t2 = t0.addingTimeInterval(20)
        CardGroupPolicy.remove([c2.id], state: &state, now: t2)
        #expect(state.cardGroups.first { $0.id == g.id }?.isDeleted == true)
        #expect(state.cardGroups.first { $0.id == g.id }?.deletedAt == t2)
        #expect(state.comments.first { $0.id == c3.id }?.groupID == nil)
    }

    @Test("dissolve returns cleared member IDs and restore brings back the group and members")
    func dissolveAndRestore() {
        let session = Session(name: "Work")
        let c1 = makeComment("1", sessionID: session.id)
        let c2 = makeComment("2", sessionID: session.id)
        var state = AppState(sessions: [session], comments: [c1, c2])

        let group = CardGroupPolicy.createGroup(named: "Alpha", in: session.id, with: [c1.id, c2.id], state: &state, now: t0)
        let cleared = CardGroupPolicy.dissolve(group.id, state: &state, now: t0.addingTimeInterval(10))

        #expect(Set(cleared) == Set([c1.id, c2.id]))
        #expect(state.cardGroups.first { $0.id == group.id }?.isDeleted == true)
        #expect(state.comments.allSatisfy { $0.groupID == nil })

        CardGroupPolicy.restore(group, memberIDs: cleared, state: &state, now: t0.addingTimeInterval(20))
        #expect(state.cardGroups.first { $0.id == group.id }?.isDeleted == false)
        #expect(state.cardGroups.first { $0.id == group.id }?.deletedAt == nil)
        #expect(state.comments.allSatisfy { $0.groupID == group.id })
    }

    @Test("Moving a comment to another session clears its groupID and triggers R3 on the old group (R7)")
    func moveSessionClearsGroupAndAppliesR3() {
        let sessionA = Session(name: "A")
        let sessionB = Session(name: "B")
        let c1 = makeComment("1", sessionID: sessionA.id)
        let c2 = makeComment("2", sessionID: sessionA.id)
        var state = AppState(sessions: [sessionA, sessionB], comments: [c1, c2])

        let group = CardGroupPolicy.createGroup(named: "Group A", in: sessionA.id, with: [c1.id, c2.id], state: &state, now: t0)

        // Mirrors CommentStore.moveComment(_:to:) when sessionID changes.
        let t1 = t0.addingTimeInterval(15)
        CardGroupPolicy.remove([c1.id], state: &state, now: t1)
        state.comments[0].sessionID = sessionB.id
        state.comments[0].updatedAt = t1

        #expect(state.comments[0].sessionID == sessionB.id)
        #expect(state.comments[0].groupID == nil)
        #expect(state.cardGroups.first { $0.id == group.id }?.isDeleted == true)
        #expect(state.comments[1].groupID == nil)
    }

    @Test("HistoryRestorationPolicy.reopen clears groupID when changing session and keeps it in the same session (R6, R7)")
    func historyReopenGroupBehavior() {
        let sessionA = Session(name: "A")
        let sessionB = Session(name: "B")
        let groupID = UUID()

        var sameSession = makeComment("Same", sessionID: sessionA.id, status: .resolved, isDeleted: true, groupID: groupID)
        HistoryRestorationPolicy.reopen(&sameSession, to: sessionA.id, now: t0.addingTimeInterval(10))
        #expect(sameSession.groupID == groupID)
        #expect(sameSession.status == .open && !sameSession.isDeleted)

        var differentSession = makeComment("Diff", sessionID: sessionA.id, status: .resolved, isDeleted: true, groupID: groupID)
        HistoryRestorationPolicy.reopen(&differentSession, to: sessionB.id, now: t0.addingTimeInterval(10))
        #expect(differentSession.sessionID == sessionB.id)
        #expect(differentSession.groupID == nil)
    }

    @Test("Dangling or deleted groupIDs resolve as ungrouped via activeGroup (R8)")
    func danglingOrDeletedGroupIDIsUngrouped() {
        let session = Session(name: "Work")
        let deletedGroup = CardGroup(
            sessionID: session.id,
            name: "Gone",
            createdAt: t0,
            updatedAt: t0,
            isDeleted: true,
            deletedAt: t0
        )
        let missingID = UUID()
        let cDeleted = makeComment("Deleted group", sessionID: session.id, groupID: deletedGroup.id)
        let cMissing = makeComment("Missing group", sessionID: session.id, groupID: missingID)
        let state = AppState(sessions: [session], comments: [cDeleted, cMissing], cardGroups: [deletedGroup])

        #expect(CardGroupPolicy.activeGroup(for: cDeleted, in: state) == nil)
        #expect(CardGroupPolicy.activeGroup(for: cMissing, in: state) == nil)
    }

    // MARK: - 4.4 AppStateMerge

    @Test("AppStateMerge keeps concurrent rename and member addition, and deletion beats rename")
    func appStateMergeCardGroups() {
        let session = Session(name: "Work")
        let group = CardGroup(sessionID: session.id, name: "Original", createdAt: t0, updatedAt: t0)
        let c1 = makeComment("1", sessionID: session.id, groupID: group.id)
        let c2 = makeComment("2", sessionID: session.id, groupID: nil)
        let base = AppState(sessions: [session], comments: [c1, c2], cardGroups: [group])

        // Ours renames the group; theirs adds c2 to the group.
        var ours = base
        ours.cardGroups[0].name = "Renamed"
        ours.cardGroups[0].updatedAt = t0.addingTimeInterval(10)

        var theirs = base
        theirs.comments[1].groupID = group.id
        theirs.comments[1].updatedAt = t0.addingTimeInterval(20)

        let merged = AppStateMerge.merge(base: base, ours: ours, theirs: theirs)
        #expect(merged.cardGroups[0].name == "Renamed")
        #expect(merged.comments[1].groupID == group.id)

        // Ours renames the group; theirs dissolves (deletes) it -> deletion wins.
        var theirsDissolved = base
        theirsDissolved.cardGroups[0].isDeleted = true
        theirsDissolved.cardGroups[0].deletedAt = t0.addingTimeInterval(30)
        theirsDissolved.comments[0].groupID = nil

        let mergedDissolve = AppStateMerge.merge(base: base, ours: ours, theirs: theirsDissolved)
        #expect(mergedDissolve.cardGroups[0].isDeleted == true)
        #expect(mergedDissolve.comments[0].groupID == nil)
    }

    // MARK: - 4.3 Board Projection

    @Test("Board projection orders trays and loose cards by representative date for newestFirst true and false")
    func boardProjectionRepresentativeDateOrdering() {
        let session = Session(name: "Work")
        let g1 = CardGroup(sessionID: session.id, name: "G1", createdAt: t0, updatedAt: t0)
        let g2 = CardGroup(sessionID: session.id, name: "G2", createdAt: t0, updatedAt: t0)

        // Timestamps:
        // t=1: loose1
        // t=2: g1_old, t=6: g1_new -> newest rep = 6, oldest rep = 2
        // t=3: g2_old, t=4: g2_new -> newest rep = 4, oldest rep = 3
        // t=5: loose2
        let loose1 = makeComment("loose1", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 1))
        let g1Old = makeComment("g1_old", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 2), groupID: g1.id)
        let g2Old = makeComment("g2_old", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 3), groupID: g2.id)
        let g2New = makeComment("g2_new", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 4), groupID: g2.id)
        let loose2 = makeComment("loose2", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 5))
        let g1New = makeComment("g1_new", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 6), groupID: g1.id)

        let comments = [loose1, g1Old, g2Old, g2New, loose2, g1New]

        let newestCols = CommentListQuery.boardColumns(
            in: comments,
            groups: [g1, g2],
            mode: .tasks,
            newestFirst: true
        )
        let newestOpen = newestCols[0]
        // Expected order (newest rep date): g1 (6), loose2 (5), g2 (4), loose1 (1)
        #expect(newestOpen.items.map(\.id) == [
            "group-\(g1.id.uuidString)",
            "card-\(loose2.id.uuidString)",
            "group-\(g2.id.uuidString)",
            "card-\(loose1.id.uuidString)",
        ])
        // BoardColumn.comments equals flattened items order (tray members contiguous).
        #expect(newestOpen.comments.map(\.commentText) == [
            "g1_new", "g1_old", "loose2", "g2_new", "g2_old", "loose1",
        ])

        let oldestCols = CommentListQuery.boardColumns(
            in: comments,
            groups: [g1, g2],
            mode: .tasks,
            newestFirst: false
        )
        let oldestOpen = oldestCols[0]
        // Expected order (oldest rep date): loose1 (1), g1 (2), g2 (3), loose2 (5)
        #expect(oldestOpen.items.map(\.id) == [
            "card-\(loose1.id.uuidString)",
            "group-\(g1.id.uuidString)",
            "group-\(g2.id.uuidString)",
            "card-\(loose2.id.uuidString)",
        ])
        #expect(oldestOpen.comments.map(\.commentText) == [
            "loose1", "g1_old", "g1_new", "g2_old", "g2_new", "loose2",
        ])
    }

    @Test("A group spanning two columns produces one fragment per column, including single-card fragments (R2)")
    func boardProjectionCrossColumnFragments() {
        let session = Session(name: "Work")
        let group = CardGroup(sessionID: session.id, name: "Split", createdAt: t0, updatedAt: t0)
        let cOpen = makeComment("Open member", sessionID: session.id, status: .open, createdAt: t0, groupID: group.id)
        let cProg = makeComment("InProgress member", sessionID: session.id, status: .inProgress, createdAt: t0.addingTimeInterval(5), groupID: group.id)

        let columns = CommentListQuery.boardColumns(
            in: [cOpen, cProg],
            groups: [group],
            mode: .tasks,
            newestFirst: true
        )

        #expect(columns[0].items.count == 1)
        if case .group(let openGroup, let openMembers) = columns[0].items[0] {
            #expect(openGroup.id == group.id)
            #expect(openMembers.map(\.id) == [cOpen.id])
        } else {
            Issue.record("Expected single-card fragment in Open column to remain .group")
        }

        #expect(columns[1].items.count == 1)
        if case .group(let progGroup, let progMembers) = columns[1].items[0] {
            #expect(progGroup.id == group.id)
            #expect(progMembers.map(\.id) == [cProg.id])
        } else {
            Issue.record("Expected single-card fragment in In Progress column to remain .group")
        }
    }

    @Test("Group drag payload round-trips and is rejected by commentID(fromDragPayload:)")
    func groupDragPayloadRoundTrip() {
        let groupID = UUID()
        for status in CommentStatus.allCases {
            let payload = CommentListQuery.groupDragPayload(groupID: groupID, status: status)
            #expect(payload.hasPrefix("remarc-group:"))
            let parsed = CommentListQuery.groupDrag(fromPayload: payload)
            #expect(parsed?.0 == groupID)
            #expect(parsed?.1 == status)
            #expect(CommentListQuery.commentID(fromDragPayload: payload) == nil)
        }
        #expect(CommentListQuery.groupDrag(fromPayload: CommentListQuery.dragPayload(forCommentID: groupID)) == nil)
        #expect(CommentListQuery.groupDrag(fromPayload: "remarc-group:not-a-uuid:open") == nil)
        #expect(CommentListQuery.groupDrag(fromPayload: "remarc-group:\(groupID.uuidString):unknown") == nil)
    }

    // MARK: - 4.5 Grouped Markdown Export

    @Test("Exporting ungrouped comments returns nil sections and keeps flat Markdown unchanged")
    @MainActor
    func exportWithoutGroupsIsUnchanged() {
        let session = Session(name: "Work")
        let c1 = makeComment("First", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 1))
        let c2 = makeComment("Second", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 2))

        #expect(CardGroupPolicy.sections(for: [c1, c2], groups: [], ungroupedTitle: "Ungrouped") == nil)

        let baseline = ExportManager.shared.markdownForComments(
            [c1, c2],
            referenceStyle: .plain,
            numberingStyle: .numbered,
            commentPrefixStyle: .none,
            dividerStyle: .blankLine,
            dateFormat: .iso,
            includeRemarkID: false,
            includeSource: false,
            includeDate: false,
            includeStatus: false,
            includeType: false
        )
        #expect(baseline == "1. First\n\n2. Second")
    }

    @Test("Exporting two groups plus loose cards orders groups by earliest member, puts Ungrouped last, and numbers continuously")
    @MainActor
    func exportTwoGroupsPlusUngrouped() throws {
        let session = Session(name: "Work")
        let gLate = CardGroup(sessionID: session.id, name: "Timing", createdAt: t0, updatedAt: t0)
        let gEarly = CardGroup(sessionID: session.id, name: "Hero Image", createdAt: t0, updatedAt: t0)

        let c1 = makeComment("Hero 1", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 10), groupID: gEarly.id)
        let cLoose = makeComment("Loose", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 15), groupID: nil)
        let c2 = makeComment("Timing 1", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 20), groupID: gLate.id)
        let c3 = makeComment("Hero 2", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 30), groupID: gEarly.id)

        let sections = try #require(
            CardGroupPolicy.sections(
                for: [c1, cLoose, c2, c3],
                groups: [gLate, gEarly],
                ungroupedTitle: "Ungrouped"
            )
        )
        #expect(sections.map(\.title) == ["Hero Image", "Timing", "Ungrouped"])
        #expect(sections[0].comments.map(\.commentText) == ["Hero 1", "Hero 2"])
        #expect(sections[1].comments.map(\.commentText) == ["Timing 1"])
        #expect(sections[2].comments.map(\.commentText) == ["Loose"])

        let ordered = sections.flatMap(\.comments)
        var titles: [UUID: String] = [:]
        for section in sections {
            if let title = section.title, let first = section.comments.first {
                titles[first.id] = title
            }
        }

        let markdown = ExportManager.shared.markdownForComments(
            ordered,
            referenceStyle: .plain,
            numberingStyle: .numbered,
            commentPrefixStyle: .none,
            dividerStyle: .blankLine,
            dateFormat: .iso,
            includeRemarkID: false,
            includeSource: false,
            includeDate: false,
            includeStatus: false,
            includeType: false,
            sectionTitles: titles
        )
        let expected = """
        ## Hero Image

        1. Hero 1

        2. Hero 2

        ## Timing

        3. Timing 1

        ## Ungrouped

        4. Loose
        """
        #expect(markdown == expected)
    }

    @Test("Exporting a single group emits one heading and omits Ungrouped")
    @MainActor
    func exportSingleGroupOnly() throws {
        let session = Session(name: "Work")
        let group = CardGroup(sessionID: session.id, name: "Checkout", createdAt: t0, updatedAt: t0)
        let c1 = makeComment("Item A", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 1), groupID: group.id)
        let c2 = makeComment("Item B", sessionID: session.id, createdAt: Date(timeIntervalSince1970: 2), groupID: group.id)

        let sections = try #require(
            CardGroupPolicy.sections(for: [c1, c2], groups: [group], ungroupedTitle: "Ungrouped")
        )
        #expect(sections.count == 1)
        #expect(sections[0].title == "Checkout")

        let markdown = ExportManager.shared.markdownForComments(
            [c1, c2],
            referenceStyle: .plain,
            numberingStyle: .numbered,
            commentPrefixStyle: .none,
            dividerStyle: .blankLine,
            dateFormat: .iso,
            includeRemarkID: false,
            includeSource: false,
            includeDate: false,
            includeStatus: false,
            includeType: false,
            sectionTitles: [c1.id: "Checkout"]
        )
        let expected = """
        ## Checkout

        1. Item A

        2. Item B
        """
        #expect(markdown == expected)
    }
}
