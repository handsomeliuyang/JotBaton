import Foundation

package enum SessionPinningPolicy {
    /// Stable groups, shared by navigation and comment destination pickers.
    package static func activeSessions(in sessions: [Session]) -> [Session] {
        let active = sessions.filter { !$0.isDeleted && !$0.isAutoDismissed }
        return active.filter(\.isInbox)
            + sortGroup(active.filter { !$0.isInbox && $0.isPinned })
            + sortGroup(active.filter { !$0.isInbox && !$0.isPinned })
    }

    private static func sortGroup(_ group: [Session]) -> [Session] {
        group.enumerated().sorted { lhs, rhs in
            let leftIndex = lhs.element.sortIndex.flatMap { $0.isFinite ? $0 : nil }
            let rightIndex = rhs.element.sortIndex.flatMap { $0.isFinite ? $0 : nil }
            switch (leftIndex, rightIndex) {
            case let (a?, b?):
                if a != b { return a < b }
                return lhs.offset < rhs.offset
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    @discardableResult
    package static func setPinned(_ pinned: Bool, for id: UUID, in state: inout AppState, now: Date) -> Bool {
        guard let index = state.sessions.firstIndex(where: { $0.id == id }),
              !state.sessions[index].isInbox, !state.sessions[index].isDeleted,
              !state.sessions[index].isAutoDismissed, state.sessions[index].isPinned != pinned else { return false }
        state.sessions[index].isPinned = pinned
        state.sessions[index].sortIndex = nil
        let occupied = state.comments.contains { $0.sessionID == id && !$0.isDeleted }
        state.sessions[index].emptySince = pinned || occupied ? nil : now
        return true
    }
}
