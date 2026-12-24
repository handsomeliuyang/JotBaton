import CorePlatform
import FeatureComments
import Foundation

extension CommentStore {
    // MARK: - Card Group Operations

    public func cardGroups(for sessionID: UUID) -> [CardGroup] {
        appState.cardGroups.filter { $0.sessionID == sessionID && !$0.isDeleted }
    }

    public var activeCardGroups: [CardGroup] {
        guard let activeID = appState.activeSessionID else { return [] }
        return cardGroups(for: activeID)
    }

    public func cardGroup(id: UUID) -> CardGroup? {
        appState.cardGroups.first { $0.id == id && !$0.isDeleted }
    }

    public func activeCardGroup(for comment: Comment) -> CardGroup? {
        CardGroupPolicy.activeGroup(for: comment, in: appState)
    }

    @discardableResult
    public func createCardGroup(
        named name: String,
        with commentIDs: [UUID],
        in targetSessionID: UUID? = nil
    ) -> CardGroup? {
        let comments = appState.comments
        let inferredSessionID = commentIDs
            .compactMap { id in comments.first(where: { $0.id == id && !$0.isDeleted })?.sessionID }
            .first
        guard let sessionID = targetSessionID ?? inferredSessionID ?? appState.activeSessionID else {
            return nil
        }

        let beforeByID = snapshotCommentsByID()
        let group = CardGroupPolicy.createGroup(
            named: name,
            in: sessionID,
            with: commentIDs,
            state: &appState,
            now: Date()
        )
        scheduleSave()
        notifyUpdatedComments(comparedTo: beforeByID)
        debugLog("CommentStore: Created card group '\(group.name)' (\(group.id))")
        return group
    }

    public func addComments(_ ids: [UUID], toGroup groupID: UUID) {
        let beforeByID = snapshotCommentsByID()
        CardGroupPolicy.add(ids, to: groupID, state: &appState, now: Date())
        scheduleSave()
        notifyUpdatedComments(comparedTo: beforeByID)
    }

    public func removeCommentsFromGroup(_ ids: [UUID]) {
        let beforeByID = snapshotCommentsByID()
        CardGroupPolicy.remove(ids, state: &appState, now: Date())
        scheduleSave()
        notifyUpdatedComments(comparedTo: beforeByID)
    }

    public func renameCardGroup(_ id: UUID, to name: String) {
        guard CardGroup.normalizedName(name) != nil else { return }
        CardGroupPolicy.rename(id, to: name, state: &appState, now: Date())
        scheduleSave()
    }

    @discardableResult
    public func dissolveCardGroup(_ id: UUID) -> (group: CardGroup, memberIDs: [UUID])? {
        guard let group = appState.cardGroups.first(where: { $0.id == id && !$0.isDeleted }) else {
            return nil
        }
        let beforeByID = snapshotCommentsByID()
        let memberIDs = CardGroupPolicy.dissolve(id, state: &appState, now: Date())
        scheduleSave()
        notifyUpdatedComments(comparedTo: beforeByID)
        debugLog("CommentStore: Dissolved card group '\(group.name)' (\(group.id))")
        return (group: group, memberIDs: memberIDs)
    }

    public func restoreCardGroup(_ group: CardGroup, memberIDs: [UUID]) {
        let beforeByID = snapshotCommentsByID()
        CardGroupPolicy.restore(group, memberIDs: memberIDs, state: &appState, now: Date())
        scheduleSave()
        notifyUpdatedComments(comparedTo: beforeByID)
        debugLog("CommentStore: Restored card group '\(group.name)' (\(group.id))")
    }

    /// One save for a whole fragment. Returns each comment's previous status for Undo.
    @discardableResult
    public func setCommentStatuses(_ ids: [UUID], to status: CommentStatus) -> [UUID: CommentStatus] {
        let now = Date()
        var previous: [UUID: CommentStatus] = [:]
        var changed = false
        for id in ids {
            if let oldStatus = applyCommentStatus(id, to: status, now: now) {
                previous[id] = oldStatus
                changed = true
            }
        }
        if changed {
            scheduleSave()
        }
        return previous
    }

    public func restoreCommentStatuses(_ previous: [UUID: CommentStatus]) {
        let now = Date()
        var changed = false
        for (id, status) in previous {
            if applyCommentStatus(id, to: status, now: now) != nil {
                changed = true
            }
        }
        if changed {
            scheduleSave()
        }
    }

    // MARK: - Helpers

    func snapshotCommentsByID() -> [UUID: Comment] {
        Dictionary(appState.comments.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    func notifyUpdatedComments(comparedTo beforeByID: [UUID: Comment], alwaysInclude: Set<UUID> = []) {
        for comment in appState.comments {
            if alwaysInclude.contains(comment.id) || (beforeByID[comment.id].map { $0 != comment } ?? false) {
                onCommentChange(.commentUpdated, comment)
            }
        }
    }
}
