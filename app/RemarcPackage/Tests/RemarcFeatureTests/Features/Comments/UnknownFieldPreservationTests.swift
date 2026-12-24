@testable import FeatureComments
@testable import RemarcFeature
import XCTest

/// Retain historical and unknown document fields through unrelated edits.
final class UnknownFieldPreservationTests: XCTestCase {
    private func roundTrip(_ json: String) throws -> [String: Any] {
        let state = try JSONDecoder().decode(AppState.self, from: Data(json.utf8))
        let out = try JSONEncoder().encode(state)
        return try XCTUnwrap(
            try JSONSerialization.jsonObject(with: out) as? [String: Any]
        )
    }

    func testDocumentLevelUnknownFieldSurvives() throws {
        let raw = try roundTrip("""
        {
          "sessions": [], "comments": [], "totalCommentsCreated": 0,
          "schemaVersion": 2,
          "somethingShippedLater": { "nested": ["a", 1, true, null] }
        }
        """)
        XCTAssertEqual(raw["schemaVersion"] as? Int, 2)
        let nested = try XCTUnwrap(raw["somethingShippedLater"] as? [String: Any])
        XCTAssertEqual((nested["nested"] as? [Any])?.count, 4)
    }

    func testSessionLevelUnknownFieldSurvives() throws {
        let raw = try roundTrip("""
        {
          "sessions": [{
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "proj", "createdAt": 807824960.0,
            "isDeleted": false, "isAutoDismissed": false,
            "workspacePath": "/Users/m/proj"
          }],
          "comments": [], "totalCommentsCreated": 0
        }
        """)
        let session = try XCTUnwrap((raw["sessions"] as? [[String: Any]])?.first)
        XCTAssertEqual(session["workspacePath"] as? String, "/Users/m/proj")
    }

    /// The concrete regression: an earlier plugin build deleted these two
    /// arrays outright on every write.
    func testModelledArraysAreNotDroppedWhenPresent() throws {
        let raw = try roundTrip("""
        {
          "sessions": [], "comments": [], "totalCommentsCreated": 3,
          "transcriptions": [{
            "id": "22222222-2222-2222-2222-222222222222",
            "text": "Archived input", "createdAt": 807824960.0,
            "appName": "Editor", "isDeleted": false
          }], "orphanedImages": []
        }
        """)
        XCTAssertEqual(raw["totalCommentsCreated"] as? Int, 3)
        let archived = try XCTUnwrap((raw["transcriptions"] as? [[String: Any]])?.first)
        XCTAssertEqual(archived["text"] as? String, "Archived input")
        XCTAssertEqual(archived["appName"] as? String, "Editor")
    }

    func testRetiredCommentTypeSurvivesEditingAnOldDocument() throws {
        let json = """
        {
          "sessions": [], "totalCommentsCreated": 1,
          "comments": [{
            "id": "33333333-3333-3333-3333-333333333333",
            "type": { "critMode": {} }, "commentText": "Existing feedback",
            "source": "Editor", "createdAt": 807824960.0, "updatedAt": 807824960.0,
            "sessionID": "11111111-1111-1111-1111-111111111111",
            "isDeleted": false, "status": "open", "attachments": []
          }]
        }
        """
        var state = try JSONDecoder().decode(AppState.self, from: Data(json.utf8))
        XCTAssertEqual(state.comments.first?.type, .critMode)
        state.comments[0].commentText = "Edited feedback"
        let saved = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(saved.comments.first?.type, .critMode)
        XCTAssertEqual(saved.comments.first?.type.identifier, "critMode")
        XCTAssertEqual(saved.comments.first?.commentText, "Edited feedback")
    }

    /// A harness this build has never heard of must keep its own name. Decoding
    /// it as `.manual` and writing `manual` back would relabel someone else's
    /// session - silently, and permanently.
    func testUnknownSessionOriginRoundTripsAsItself() throws {
        let raw = try roundTrip("""
        {
          "sessions": [{
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "proj", "createdAt": 807824960.0,
            "isDeleted": false, "isAutoDismissed": false,
            "origin": "someFutureHarness"
          }],
          "comments": [], "totalCommentsCreated": 0
        }
        """)
        let session = try XCTUnwrap((raw["sessions"] as? [[String: Any]])?.first)
        XCTAssertEqual(session["origin"] as? String, "someFutureHarness")
    }

    func testKnownOriginsStillEncodeNormally() throws {
        for origin in ["manual", "claudeCode", "codex", "omp"] {
            let raw = try roundTrip("""
            {
              "sessions": [{
                "id": "11111111-1111-1111-1111-111111111111",
                "name": "proj", "createdAt": 807824960.0,
                "isDeleted": false, "isAutoDismissed": false,
                "origin": "\(origin)"
              }],
              "comments": [], "totalCommentsCreated": 0
            }
            """)
            let session = try XCTUnwrap((raw["sessions"] as? [[String: Any]])?.first)
            XCTAssertEqual(session["origin"] as? String, origin)
        }
    }

    func testEditingLegacyCommentKeepsItsSessionPairing() throws {
        let json = """
        {
          "sessions": [{
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "Existing review", "createdAt": 807824960.0,
            "isDeleted": false, "isAutoDismissed": false,
            "origin": "claudeCode", "claudeCodeSessionId": "legacy-conversation"
          }],
          "comments": [{
            "id": "33333333-3333-3333-3333-333333333333",
            "type": { "quickNote": {} }, "commentText": "Original feedback",
            "source": "Editor", "createdAt": 807824960.0, "updatedAt": 807824960.0,
            "sessionID": "11111111-1111-1111-1111-111111111111",
            "isDeleted": false, "status": "handedOff", "attachments": [],
            "wakeRequestedAt": 807824961.0
          }],
          "totalCommentsCreated": 1
        }
        """
        var state = try JSONDecoder().decode(AppState.self, from: Data(json.utf8))
        state.comments[0].commentText = "Edited feedback"

        let encoded = try JSONEncoder().encode(state)
        let saved = try JSONDecoder().decode(AppState.self, from: encoded)
        XCTAssertEqual(saved.sessions.first?.name, "Existing review")
        // The retired pairing ID is no longer modelled, so it is preserved verbatim.
        XCTAssertEqual(saved.sessions.first?.unknownFields["claudeCodeSessionId"], .string("legacy-conversation"))
        XCTAssertEqual(saved.comments.first?.sessionID, saved.sessions.first?.id)
        XCTAssertEqual(saved.comments.first?.commentText, "Edited feedback")
        XCTAssertEqual(saved.comments.first?.status, .reusable)
    }

    /// A field this build models is the authority for its own key: a preserved
    /// copy must never shadow it.
    func testPreservedFieldsCannotOverwriteModelledOnes() throws {
        var state = AppState(totalCommentsCreated: 7)
        state.unknownFields["totalCommentsCreated"] = .number(999)
        let raw = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(state))
                as? [String: Any]
        )
        XCTAssertEqual(raw["totalCommentsCreated"] as? Int, 7)
    }

    func testCommentAndCardGroupUnknownFieldsSurviveRoundTrip() throws {
        let raw = try roundTrip("""
        {
          "sessions": [{
            "id": "11111111-1111-1111-1111-111111111111",
            "name": "proj", "createdAt": 807824960.0,
            "isDeleted": false, "isAutoDismissed": false
          }],
          "cardGroups": [{
            "id": "44444444-4444-4444-4444-444444444444",
            "sessionID": "11111111-1111-1111-1111-111111111111",
            "name": "Group",
            "createdAt": 807824960.0,
            "updatedAt": 807824960.0,
            "isDeleted": false,
            "futureGroupFlag": true
          }],
          "comments": [{
            "id": "33333333-3333-3333-3333-333333333333",
            "type": { "quickNote": {} }, "commentText": "Note",
            "source": "Editor", "createdAt": 807824960.0, "updatedAt": 807824960.0,
            "sessionID": "11111111-1111-1111-1111-111111111111",
            "isDeleted": false, "status": "open", "attachments": [],
            "groupID": "44444444-4444-4444-4444-444444444444",
            "futureField": { "a": 1 }
          }],
          "totalCommentsCreated": 1
        }
        """)
        let comment = try XCTUnwrap((raw["comments"] as? [[String: Any]])?.first)
        let futureField = try XCTUnwrap(comment["futureField"] as? [String: Any])
        XCTAssertEqual(futureField["a"] as? Int, 1)
        XCTAssertEqual(comment["groupID"] as? String, "44444444-4444-4444-4444-444444444444")

        let group = try XCTUnwrap((raw["cardGroups"] as? [[String: Any]])?.first)
        XCTAssertEqual(group["futureGroupFlag"] as? Bool, true)
    }
}
