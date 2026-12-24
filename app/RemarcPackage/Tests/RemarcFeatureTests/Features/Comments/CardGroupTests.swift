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
}
