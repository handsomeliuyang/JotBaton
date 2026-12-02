@testable import FeatureComments
@testable import RemarcFeature
import Foundation
import Testing

@Suite("Session manual ordering")
struct SessionOrderingTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func session(
        _ name: String,
        pinned: Bool = false,
        sortIndex: Double? = nil,
        deleted: Bool = false,
        autoDismissed: Bool = false
    ) -> Session {
        Session(
            name: name,
            createdAt: now,
            isDeleted: deleted,
            deletedAt: deleted ? now : nil,
            isAutoDismissed: autoDismissed,
            autoDismissedAt: autoDismissed ? now : nil,
            isPinned: pinned,
            sortIndex: sortIndex
        )
    }

    @Test("Moving within a group reorders and renumbers every session in that group starting at 0")
    func moveWithinGroupAndRenumber() {
        let inbox = Session(name: CommentConstants.inboxSessionName)
        let pinA = session("Pin A", pinned: true)
        let pinB = session("Pin B", pinned: true)
        let a = session("A")
        let b = session("B")
        let c = session("C")
        var state = AppState(sessions: [inbox, pinA, pinB, a, b, c])

        #expect(SessionOrderingPolicy.move(c.id, toGroupIndex: 0, in: &state))
        #expect(SessionPinningPolicy.activeSessions(in: state.sessions).map(\.id)
                == [inbox.id, pinA.id, pinB.id, c.id, a.id, b.id])
        let byID = Dictionary(uniqueKeysWithValues: state.sessions.map { ($0.id, $0) })
        #expect(byID[c.id]?.sortIndex == 0)
        #expect(byID[a.id]?.sortIndex == 1)
        #expect(byID[b.id]?.sortIndex == 2)
        // Other group remains untouched.
        #expect(byID[pinA.id]?.sortIndex == nil)
        #expect(byID[pinB.id]?.sortIndex == nil)
        #expect(byID[inbox.id]?.sortIndex == nil)

        // Move downward within the same group.
        #expect(SessionOrderingPolicy.move(c.id, toGroupIndex: 2, in: &state))
        #expect(SessionPinningPolicy.activeSessions(in: state.sessions).map(\.id)
                == [inbox.id, pinA.id, pinB.id, a.id, b.id, c.id])
        let afterDown = Dictionary(uniqueKeysWithValues: state.sessions.map { ($0.id, $0) })
        #expect(afterDown[a.id]?.sortIndex == 0)
        #expect(afterDown[b.id]?.sortIndex == 1)
        #expect(afterDown[c.id]?.sortIndex == 2)

        // Pinned group reorders independently.
        #expect(SessionOrderingPolicy.move(pinB.id, toGroupIndex: 0, in: &state))
        #expect(SessionPinningPolicy.activeSessions(in: state.sessions).map(\.id)
                == [inbox.id, pinB.id, pinA.id, a.id, b.id, c.id])
        let afterPin = Dictionary(uniqueKeysWithValues: state.sessions.map { ($0.id, $0) })
        #expect(afterPin[pinB.id]?.sortIndex == 0)
        #expect(afterPin[pinA.id]?.sortIndex == 1)
    }

    @Test("Inbox, deleted, and auto-dismissed sessions cannot be moved")
    func ineligibleSessionsRejected() {
        let inbox = Session(name: CommentConstants.inboxSessionName)
        let deleted = session("Deleted", deleted: true)
        let dismissed = session("Dismissed", autoDismissed: true)
        let activeA = session("A")
        let activeB = session("B")
        var state = AppState(sessions: [inbox, deleted, dismissed, activeA, activeB])

        #expect(!SessionOrderingPolicy.move(inbox.id, toGroupIndex: 0, in: &state))
        #expect(!SessionOrderingPolicy.move(deleted.id, toGroupIndex: 0, in: &state))
        #expect(!SessionOrderingPolicy.move(dismissed.id, toGroupIndex: 0, in: &state))
        #expect(!SessionOrderingPolicy.move(UUID(), toGroupIndex: 0, in: &state))
        #expect(!SessionOrderingPolicy.move(activeA.id, toPositionOf: inbox.id, in: &state))
        #expect(state.sessions.allSatisfy { $0.sortIndex == nil })
    }

    @Test("Cross-group and out-of-range moves are rejected")
    func crossGroupAndOutOfRangeRejected() {
        let inbox = Session(name: CommentConstants.inboxSessionName)
        let pin1 = session("Pin 1", pinned: true)
        let pin2 = session("Pin 2", pinned: true)
        let norm1 = session("Norm 1")
        let norm2 = session("Norm 2")
        var state = AppState(sessions: [inbox, pin1, pin2, norm1, norm2])

        #expect(SessionOrderingPolicy.targetGroupIndex(moving: norm1.id, to: pin1.id, in: state.sessions) == nil)
        #expect(SessionOrderingPolicy.targetGroupIndex(moving: pin1.id, to: norm1.id, in: state.sessions) == nil)
        #expect(SessionOrderingPolicy.targetGroupIndex(moving: norm1.id, to: inbox.id, in: state.sessions) == nil)
        #expect(!SessionOrderingPolicy.move(norm1.id, toPositionOf: pin1.id, in: &state))
        #expect(!SessionOrderingPolicy.move(pin1.id, toPositionOf: norm1.id, in: &state))
        #expect(!SessionOrderingPolicy.move(norm1.id, toGroupIndex: -1, in: &state))
        #expect(!SessionOrderingPolicy.move(norm1.id, toGroupIndex: 2, in: &state))
        #expect(state.sessions.allSatisfy { $0.sortIndex == nil })
    }

    @Test("Moving a session to its current index returns false without mutating sortIndex")
    func moveToSameIndexReturnsFalse() {
        let a = session("A")
        let b = session("B")
        var state = AppState(sessions: [a, b])

        #expect(!SessionOrderingPolicy.move(a.id, toGroupIndex: 0, in: &state))
        #expect(!SessionOrderingPolicy.move(b.id, toGroupIndex: 1, in: &state))
        #expect(state.sessions.allSatisfy { $0.sortIndex == nil })
    }

    @Test("Nil sortIndex values follow sorted ones while preserving array order and ties stay stable")
    func nilAndTieSortingIsStable() {
        let u1 = session("U1")
        let s2 = session("S2", sortIndex: 2)
        let u2 = session("U2")
        let s0a = session("S0a", sortIndex: 0)
        let s0b = session("S0b", sortIndex: 0)
        let s1 = session("S1", sortIndex: 1)
        let u3 = session("U3")

        let ordered = SessionPinningPolicy.activeSessions(in: [u1, s2, u2, s0a, s0b, s1, u3])
        #expect(ordered.map(\.id) == [s0a.id, s0b.id, s1.id, s2.id, u1.id, u2.id, u3.id])
    }

    @Test("Pinning or unpinning clears sortIndex so the session lands at the end of its new group")
    func pinAndUnpinClearSortIndex() {
        let pin1 = session("Pin 1", pinned: true, sortIndex: 0)
        let pin2 = session("Pin 2", pinned: true, sortIndex: 1)
        let norm1 = session("Norm 1", sortIndex: 0)
        let norm2 = session("Norm 2", sortIndex: 1)
        var state = AppState(sessions: [pin1, pin2, norm1, norm2])

        #expect(SessionPinningPolicy.setPinned(true, for: norm1.id, in: &state, now: now))
        #expect(state.sessions.first { $0.id == norm1.id }?.sortIndex == nil)
        #expect(SessionPinningPolicy.activeSessions(in: state.sessions).map(\.id)
                == [pin1.id, pin2.id, norm1.id, norm2.id])

        #expect(SessionPinningPolicy.setPinned(false, for: pin1.id, in: &state, now: now))
        #expect(state.sessions.first { $0.id == pin1.id }?.sortIndex == nil)
        #expect(SessionPinningPolicy.activeSessions(in: state.sessions).map(\.id)
                == [pin2.id, norm1.id, norm2.id, pin1.id])
    }

    @Test("Session sortIndex encoding omits nil, defaults missing to nil, round-trips, and older readers preserve it in unknownFields")
    func sortIndexCodableCompatibility() throws {
        // Omitted when nil; missing key decodes as nil.
        let plain = session("Plain")
        let plainData = try JSONEncoder().encode(plain)
        let plainJSON = try #require(JSONSerialization.jsonObject(with: plainData) as? [String: Any])
        #expect(plainJSON["sortIndex"] == nil)
        let decodedPlain = try JSONDecoder().decode(Session.self, from: plainData)
        #expect(decodedPlain.sortIndex == nil)

        // Round-trips when set and does not leak into unknownFields.
        let ordered = session("Ordered", sortIndex: 2.5)
        let orderedData = try JSONEncoder().encode(ordered)
        let orderedJSON = try #require(JSONSerialization.jsonObject(with: orderedData) as? [String: Any])
        #expect(orderedJSON["sortIndex"] as? Double == 2.5)
        let decodedOrdered = try JSONDecoder().decode(Session.self, from: orderedData)
        #expect(decodedOrdered.sortIndex == 2.5)
        #expect(decodedOrdered.unknownFields["sortIndex"] == nil)
        #expect(decodedOrdered == ordered)

        // An older build whose modelledKeys do not include "sortIndex" stores it in
        // unknownFields and writes it back intact.
        struct LegacySession: Codable {
            let id: UUID
            let name: String
            let createdAt: Date
            let isDeleted: Bool
            let isAutoDismissed: Bool
            let unknownFields: [String: JSONValue]

            private static let legacyModelledKeys: Set<String> = [
                "id", "name", "createdAt", "isDeleted", "deletedAt",
                "isAutoDismissed", "autoDismissedAt", "emptySince", "isPinned", "origin",
            ]

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: DynamicCodingKey.self)
                id = try c.decode(UUID.self, forKey: DynamicCodingKey("id"))
                name = try c.decode(String.self, forKey: DynamicCodingKey("name"))
                createdAt = try c.decode(Date.self, forKey: DynamicCodingKey("createdAt"))
                isDeleted = try c.decode(Bool.self, forKey: DynamicCodingKey("isDeleted"))
                isAutoDismissed = try c.decode(Bool.self, forKey: DynamicCodingKey("isAutoDismissed"))
                unknownFields = c.unknownFields(besides: Self.legacyModelledKeys)
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: DynamicCodingKey.self)
                try c.encode(id, forKey: DynamicCodingKey("id"))
                try c.encode(name, forKey: DynamicCodingKey("name"))
                try c.encode(createdAt, forKey: DynamicCodingKey("createdAt"))
                try c.encode(isDeleted, forKey: DynamicCodingKey("isDeleted"))
                try c.encode(isAutoDismissed, forKey: DynamicCodingKey("isAutoDismissed"))
                try c.encodeUnknownFields(unknownFields, skipping: Self.legacyModelledKeys)
            }
        }

        let legacyRead = try JSONDecoder().decode(LegacySession.self, from: orderedData)
        #expect(legacyRead.unknownFields["sortIndex"] == .number(2.5))
        let legacyWritten = try JSONEncoder().encode(legacyRead)
        let reRead = try JSONDecoder().decode(Session.self, from: legacyWritten)
        #expect(reRead.sortIndex == 2.5)
    }

    @Test("Drag payload format accepts only remarc-session prefix with valid UUID")
    func dragPayloadParsing() {
        let id = UUID()
        let payload = SessionOrderingPolicy.dragPayload(for: id)
        #expect(payload == "remarc-session:\(id.uuidString)")
        #expect(SessionOrderingPolicy.sessionID(fromDragPayload: payload) == id)
        #expect(SessionOrderingPolicy.sessionID(fromDragPayload: "remarc-comment:\(id.uuidString)") == nil)
        #expect(SessionOrderingPolicy.sessionID(fromDragPayload: id.uuidString) == nil)
        #expect(SessionOrderingPolicy.sessionID(fromDragPayload: "remarc-session:not-a-uuid") == nil)
    }
}
