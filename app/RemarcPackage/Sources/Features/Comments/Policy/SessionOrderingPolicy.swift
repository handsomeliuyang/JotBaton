import Foundation

package enum SessionOrderingPolicy {
    package static let dragPayloadPrefix = "remarc-session:"

    package static func dragPayload(for id: UUID) -> String {
        "\(dragPayloadPrefix)\(id.uuidString)"
    }

    package static func sessionID(fromDragPayload payload: String) -> UUID? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(dragPayloadPrefix) else { return nil }
        return UUID(uuidString: String(trimmed.dropFirst(dragPayloadPrefix.count)))
    }

    /// Returns the 0-based group index of `targetID` when `sourceID` and `targetID`
    /// belong to the same non-inbox active group, or `nil` for Inbox, missing, or cross-group moves.
    package static func targetGroupIndex(
        moving sourceID: UUID,
        to targetID: UUID,
        in sessions: [Session]
    ) -> Int? {
        let active = SessionPinningPolicy.activeSessions(in: sessions)
        guard let source = active.first(where: { $0.id == sourceID }),
              let target = active.first(where: { $0.id == targetID }),
              !source.isInbox, !target.isInbox,
              source.isPinned == target.isPinned else {
            return nil
        }
        let group = active.filter { !$0.isInbox && $0.isPinned == source.isPinned }
        return group.firstIndex(where: { $0.id == targetID })
    }

    /// Moves `id` to `destination` (0-based index within its own group).
    /// Inbox, deleted or auto-dismissed sessions, out-of-range destinations,
    /// and no-op moves return false.
    @discardableResult
    package static func move(_ id: UUID, toGroupIndex destination: Int, in state: inout AppState) -> Bool {
        guard let session = state.sessions.first(where: { $0.id == id }),
              !session.isInbox, !session.isDeleted, !session.isAutoDismissed else {
            return false
        }
        let active = SessionPinningPolicy.activeSessions(in: state.sessions)
        var groupIDs = active
            .filter { !$0.isInbox && $0.isPinned == session.isPinned }
            .map(\.id)
        guard let currentIndex = groupIDs.firstIndex(of: id),
              groupIDs.indices.contains(destination),
              currentIndex != destination else {
            return false
        }
        let moved = groupIDs.remove(at: currentIndex)
        groupIDs.insert(moved, at: destination)
        for (offset, memberID) in groupIDs.enumerated() {
            if let index = state.sessions.firstIndex(where: { $0.id == memberID }) {
                state.sessions[index].sortIndex = Double(offset)
            }
        }
        return true
    }

    /// Moves `id` to the position of `targetID` when both are in the same non-inbox active group.
    /// Cross-group, Inbox, or no-op moves return false.
    @discardableResult
    package static func move(_ id: UUID, toPositionOf targetID: UUID, in state: inout AppState) -> Bool {
        guard let destination = targetGroupIndex(moving: id, to: targetID, in: state.sessions) else {
            return false
        }
        return move(id, toGroupIndex: destination, in: &state)
    }
}
