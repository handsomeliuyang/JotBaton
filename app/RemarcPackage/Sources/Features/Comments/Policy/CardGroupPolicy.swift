import CoreLocalization
import Foundation

package enum CardGroupPolicy {
    /// Live members: same group, not deleted (any status).
    package static func members(of groupID: UUID, in state: AppState) -> [Comment] {
        state.comments.filter { !$0.isDeleted && $0.groupID == groupID }
    }

    /// A group usable for display: exists, not deleted. Dangling IDs read as ungrouped (R8).
    package static func activeGroup(for comment: Comment, in state: AppState) -> CardGroup? {
        guard let groupID = comment.groupID else { return nil }
        return state.cardGroups.first { $0.id == groupID && !$0.isDeleted }
    }

    @discardableResult
    package static func createGroup(
        named rawName: String,
        in sessionID: UUID,
        with commentIDs: [UUID],
        state: inout AppState,
        now: Date
    ) -> CardGroup {
        let name = CardGroup.normalizedName(rawName) ?? L10n.tr("New Group")
        let group = CardGroup(
            sessionID: sessionID,
            name: name,
            createdAt: now,
            updatedAt: now
        )
        state.cardGroups.append(group)

        let idSet = Set(commentIDs)
        let eligibleIDs = state.comments
            .filter { idSet.contains($0.id) && !$0.isDeleted && $0.sessionID == sessionID }
            .map(\.id)
        if !eligibleIDs.isEmpty {
            remove(eligibleIDs, state: &state, now: now)
            let eligibleSet = Set(eligibleIDs)
            for index in state.comments.indices where eligibleSet.contains(state.comments[index].id) {
                state.comments[index].groupID = group.id
                state.comments[index].updatedAt = now
            }
        }
        return group
    }

    package static func add(
        _ commentIDs: [UUID],
        to groupID: UUID,
        state: inout AppState,
        now: Date
    ) {
        guard let groupIndex = state.cardGroups.firstIndex(where: { $0.id == groupID && !$0.isDeleted }) else {
            return
        }
        let targetSessionID = state.cardGroups[groupIndex].sessionID
        let idSet = Set(commentIDs)
        let eligibleIDs = state.comments
            .filter { idSet.contains($0.id) && !$0.isDeleted && $0.sessionID == targetSessionID && $0.groupID != groupID }
            .map(\.id)
        guard !eligibleIDs.isEmpty else { return }

        let previousGroupIDs = Set(
            state.comments
                .filter { idSet.contains($0.id) && !$0.isDeleted && $0.sessionID == targetSessionID }
                .compactMap(\.groupID)
                .filter { $0 != groupID }
        )

        let eligibleSet = Set(eligibleIDs)
        for index in state.comments.indices where eligibleSet.contains(state.comments[index].id) {
            state.comments[index].groupID = groupID
            state.comments[index].updatedAt = now
        }
        state.cardGroups[groupIndex].updatedAt = now

        for previousID in previousGroupIDs {
            if let prevIndex = state.cardGroups.firstIndex(where: { $0.id == previousID && !$0.isDeleted }) {
                state.cardGroups[prevIndex].updatedAt = now
            }
            dissolveIfSingleton(previousID, state: &state, now: now)
        }
    }

    /// Clears groupID, then applies R3 to every group that lost a member.
    package static func remove(
        _ commentIDs: [UUID],
        state: inout AppState,
        now: Date
    ) {
        let idSet = Set(commentIDs)
        var affectedGroups = Set<UUID>()
        for index in state.comments.indices where idSet.contains(state.comments[index].id) {
            if let existingGroupID = state.comments[index].groupID {
                affectedGroups.insert(existingGroupID)
                state.comments[index].groupID = nil
                state.comments[index].updatedAt = now
            }
        }
        for groupID in affectedGroups {
            if let groupIndex = state.cardGroups.firstIndex(where: { $0.id == groupID && !$0.isDeleted }) {
                state.cardGroups[groupIndex].updatedAt = now
            }
            dissolveIfSingleton(groupID, state: &state, now: now)
        }
    }

    package static func rename(
        _ groupID: UUID,
        to rawName: String,
        state: inout AppState,
        now: Date
    ) {
        guard let name = CardGroup.normalizedName(rawName),
              let index = state.cardGroups.firstIndex(where: { $0.id == groupID && !$0.isDeleted }) else {
            return
        }
        guard state.cardGroups[index].name != name else { return }
        state.cardGroups[index].name = name
        state.cardGroups[index].updatedAt = now
    }

    /// Marks the group deleted and clears groupID on all its members. Returns the cleared IDs for Undo.
    @discardableResult
    package static func dissolve(
        _ groupID: UUID,
        state: inout AppState,
        now: Date
    ) -> [UUID] {
        guard let groupIndex = state.cardGroups.firstIndex(where: { $0.id == groupID && !$0.isDeleted }) else {
            return []
        }
        state.cardGroups[groupIndex].isDeleted = true
        state.cardGroups[groupIndex].deletedAt = now
        state.cardGroups[groupIndex].updatedAt = now

        var clearedIDs: [UUID] = []
        for index in state.comments.indices where state.comments[index].groupID == groupID {
            state.comments[index].groupID = nil
            state.comments[index].updatedAt = now
            clearedIDs.append(state.comments[index].id)
        }
        return clearedIDs
    }

    /// Restores a previously dissolved group and re-attaches its eligible members.
    package static func restore(
        _ group: CardGroup,
        memberIDs: [UUID],
        state: inout AppState,
        now: Date
    ) {
        if let index = state.cardGroups.firstIndex(where: { $0.id == group.id }) {
            state.cardGroups[index].isDeleted = false
            state.cardGroups[index].deletedAt = nil
            state.cardGroups[index].name = group.name
            state.cardGroups[index].updatedAt = now
        } else {
            var restored = group
            restored.isDeleted = false
            restored.deletedAt = nil
            restored.updatedAt = now
            state.cardGroups.append(restored)
        }

        let idSet = Set(memberIDs)
        for index in state.comments.indices
            where idSet.contains(state.comments[index].id)
                && state.comments[index].sessionID == group.sessionID {
            state.comments[index].groupID = group.id
            state.comments[index].updatedAt = now
        }
    }

    /// Applies a composer's group selection to a newly created comment in `sessionID`.
    @discardableResult
    package static func applySelection(
        _ selection: CardGroupSelection,
        to commentID: UUID,
        in sessionID: UUID,
        state: inout AppState,
        now: Date
    ) -> CardGroup? {
        switch selection {
        case .none:
            return nil
        case .existing(let groupID):
            add([commentID], to: groupID, state: &state, now: now)
            return state.cardGroups.first { $0.id == groupID && !$0.isDeleted && $0.sessionID == sessionID }
        case .new(let rawName):
            guard let name = CardGroup.normalizedName(rawName) else { return nil }
            return createGroup(named: name, in: sessionID, with: [commentID], state: &state, now: now)
        }
    }

    /// R3: When a user action leaves at most one live member in a group, auto-dissolve it.
    private static func dissolveIfSingleton(_ groupID: UUID, state: inout AppState, now: Date) {
        guard state.cardGroups.contains(where: { $0.id == groupID && !$0.isDeleted }) else { return }
        if members(of: groupID, in: state).count <= 1 {
            _ = dissolve(groupID, state: &state, now: now)
        }
    }

    // MARK: - Grouped Markdown Export Sections

    package struct ExportSection: Equatable, Sendable {
        package let title: String?
        package let comments: [Comment]
    }

    /// Groups `comments` into ordered sections when at least one comment belongs to
    /// an active group; returns `nil` when none are grouped so callers keep the
    /// exact existing flat output.
    package static func sections(
        for comments: [Comment],
        groups: [CardGroup],
        ungroupedTitle: String
    ) -> [ExportSection]? {
        let activeGroupsByID = Dictionary(
            groups.filter { !$0.isDeleted }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var groupedComments: [UUID: [Comment]] = [:]
        var ungrouped: [Comment] = []

        for comment in comments {
            if let groupID = comment.groupID,
               let group = activeGroupsByID[groupID],
               group.sessionID == comment.sessionID {
                groupedComments[groupID, default: []].append(comment)
            } else {
                ungrouped.append(comment)
            }
        }

        guard !groupedComments.isEmpty else { return nil }

        let sortedGroupIDs = groupedComments.keys.sorted { lhsID, rhsID in
            let lhsMin = groupedComments[lhsID]?.map(\.createdAt).min() ?? .distantFuture
            let rhsMin = groupedComments[rhsID]?.map(\.createdAt).min() ?? .distantFuture
            if lhsMin != rhsMin { return lhsMin < rhsMin }
            return lhsID.uuidString < rhsID.uuidString
        }

        var result: [ExportSection] = []
        result.reserveCapacity(sortedGroupIDs.count + (ungrouped.isEmpty ? 0 : 1))
        for groupID in sortedGroupIDs {
            guard let group = activeGroupsByID[groupID],
                  let members = groupedComments[groupID],
                  !members.isEmpty else { continue }
            result.append(ExportSection(title: group.name, comments: members))
        }
        if !ungrouped.isEmpty {
            result.append(ExportSection(title: ungroupedTitle, comments: ungrouped))
        }
        return result
    }
}
