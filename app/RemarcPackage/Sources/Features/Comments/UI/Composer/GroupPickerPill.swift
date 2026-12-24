import AppKit
import CoreLocalization
import CoreTheme
import CoreUI
import FeatureComments
import SwiftUI

// MARK: - Last Used Group Preference

enum CardGroupPreferences {
    static let lastUsedIDKey = "cardGroupLastUsedID"

    static var lastUsedGroupID: UUID? {
        get {
            UserDefaults.standard.string(forKey: lastUsedIDKey).flatMap(UUID.init(uuidString:))
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.uuidString, forKey: lastUsedIDKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastUsedIDKey)
            }
        }
    }
}

// MARK: - Dropdown Option Model

struct CardGroupOption: Identifiable, Equatable {
    let group: CardGroup
    let unresolvedCount: Int
    let statusLabel: String

    var id: UUID { group.id }
}

// MARK: - Shared Card Group Actions & Menu Helpers

@MainActor
enum CardGroupMenu {
    /// Active groups in `sessionID` that have at least one non-deleted, unresolved member
    /// (plus `includingGroupID` if still active), with the last-used group pinned first
    /// and the rest ordered by `updatedAt` descending.
    static func options(
        for sessionID: UUID,
        persistence: CommentStore,
        includingGroupID: UUID? = nil
    ) -> [CardGroupOption] {
        let unresolvedComments = persistence.comments(for: sessionID).filter { $0.status != .resolved }
        let byGroup = Dictionary(grouping: unresolvedComments, by: \.groupID)
        let activeGroups = persistence.cardGroups(for: sessionID)

        var list: [CardGroupOption] = []
        list.reserveCapacity(activeGroups.count)

        for group in activeGroups {
            let members = byGroup[group.id] ?? []
            guard !members.isEmpty || group.id == includingGroupID else { continue }
            let statuses = Set(members.map(\.status))
            let statusLabel: String
            if statuses.count == 1, let only = statuses.first {
                statusLabel = only.label
            } else if statuses.isEmpty {
                statusLabel = CommentStatus.open.label
            } else {
                statusLabel = L10n.tr("Mixed")
            }
            list.append(CardGroupOption(
                group: group,
                unresolvedCount: members.count,
                statusLabel: statusLabel
            ))
        }

        let lastUsedID = CardGroupPreferences.lastUsedGroupID
        list.sort { lhs, rhs in
            let lhsLast = lhs.group.id == lastUsedID
            let rhsLast = rhs.group.id == lastUsedID
            if lhsLast != rhsLast { return lhsLast }
            if lhs.group.updatedAt != rhs.group.updatedAt {
                return lhs.group.updatedAt > rhs.group.updatedAt
            }
            return lhs.group.id.uuidString < rhs.group.id.uuidString
        }
        return list
    }

    /// Immediately applies `selection` to an existing `comment`, records last-used group,
    /// and shows a confirmation toast. Returns the resulting resolved selection.
    @discardableResult
    static func assign(_ comment: Comment, to selection: CardGroupSelection) -> CardGroupSelection {
        let persistence = AppServices.shared.comments
        switch selection {
        case .none:
            guard persistence.activeCardGroup(for: comment) != nil else { return .none }
            persistence.removeCommentsFromGroup([comment.id])
            ToastManager.shared.show(L10n.tr("Removed from group"))
            return .none

        case .existing(let groupID):
            guard let targetGroup = persistence.cardGroup(id: groupID),
                  targetGroup.sessionID == comment.sessionID else {
                return selection
            }
            if comment.groupID != groupID {
                persistence.addComments([comment.id], toGroup: groupID)
                ToastManager.shared.show(L10n.tr("Added to \"\(targetGroup.name)\""))
            }
            CardGroupPreferences.lastUsedGroupID = groupID
            return .existing(groupID)

        case .new(let rawName):
            guard let name = CardGroup.normalizedName(rawName),
                  let created = persistence.createCardGroup(
                    named: name,
                    with: [comment.id],
                    in: comment.sessionID
                  ) else {
                return comment.groupID.map(CardGroupSelection.existing) ?? .none
            }
            CardGroupPreferences.lastUsedGroupID = created.id
            ToastManager.shared.show(L10n.tr("Created group \"\(created.name)\""))
            return .existing(created.id)
        }
    }

    /// Prompts for a new group name via NSAlert and assigns `comment` to it.
    static func promptNewGroupAndAssign(_ comment: Comment) {
        let alert = NSAlert()
        alert.messageText = L10n.tr("New Group\u{2026}")
        alert.addButton(withTitle: L10n.tr("Create"))
        alert.addButton(withTitle: L10n.tr("Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = L10n.tr("Group name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            _ = assign(comment, to: .new(name: field.stringValue))
        }
    }

    /// Presents the shared group dropdown panel below `anchor` for a card.
    static func show(
        for comment: Comment,
        anchor: AnchorViewRef,
        colorScheme: ColorScheme,
        onDismiss: @escaping () -> Void = {}
    ) {
        guard let screenFrame = anchor.screenFrame() else {
            onDismiss()
            return
        }
        let persistence = AppServices.shared.comments
        let currentGroup = persistence.activeCardGroup(for: comment)
        let currentSelection: CardGroupSelection = currentGroup.map { .existing($0.id) } ?? .none
        let options = options(
            for: comment.sessionID,
            persistence: persistence,
            includingGroupID: currentGroup?.id
        )

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 200,
            colorScheme: colorScheme,
            anchorWindowLevel: anchor.windowLevel(),
            onDismiss: onDismiss
        ) {
            CardGroupDropdownPanel(
                options: options,
                currentSelection: currentSelection,
                isComposer: false,
                colorScheme: colorScheme,
                onSelect: { newSelection in
                    _ = assign(comment, to: newSelection)
                    DropdownPanelController.shared.dismiss()
                }
            )
        }
    }
}

// MARK: - Composer Group Picker Pill

struct GroupPickerPill: View {
    @ObservedObject private var localization = LocalizationManager.shared
    @Binding var selection: CardGroupSelection
    let mode: Mode
    let sessionID: UUID?
    let comment: Comment?

    @ObservedObject private var persistence = AppServices.shared.comments
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var isOpen = false
    @State private var anchorRef = AnchorViewRef()

    enum Mode {
        /// Creating a new comment - choice stays a draft until Save.
        case create
        /// Editing an existing comment - choice applies immediately.
        case edit
    }

    private var effectiveSessionID: UUID? {
        sessionID ?? comment?.sessionID ?? persistence.appState.activeSessionID
    }

    private var isActiveSelection: Bool {
        switch selection {
        case .none:
            return false
        case .existing(let id):
            return persistence.cardGroup(id: id) != nil
        case .new(let name):
            return CardGroup.normalizedName(name) != nil
        }
    }

    private var displayName: String {
        switch selection {
        case .none:
            return L10n.tr("No group")
        case .existing(let id):
            return persistence.cardGroup(id: id)?.name ?? L10n.tr("No group")
        case .new(let name):
            return CardGroup.normalizedName(name) ?? L10n.tr("No group")
        }
    }

    private var isPendingNewGroup: Bool {
        if case .new(let name) = selection {
            return CardGroup.normalizedName(name) != nil
        }
        return false
    }

    var body: some View {
        Button {
            if isOpen {
                DropdownPanelController.shared.dismiss()
            } else {
                showDropdown()
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "square.stack")
                    .font(.system(size: 9.5, weight: .medium))
                Text(displayName)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if isPendingNewGroup {
                    Text(L10n.tr("New"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(Color.remarcPrimary(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.14))
                        )
                        .fixedSize()
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(chevronColor)
            }
            .foregroundStyle(textColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(backgroundColor)
            )
            .overlay(
                Capsule()
                    .strokeBorder(borderColor, lineWidth: 0.5)
            )
            .contentShape(Capsule())
            .overlay(DropdownAnchor(ref: anchorRef))
        }
        .buttonStyle(.plain)
        .help(isActiveSelection ? L10n.tr("Group: \(displayName)") : L10n.tr("Choose group"))
        .accessibilityLabel(L10n.tr("Choose group"))
        .accessibilityValue(displayName)
        .accessibilityIdentifier("remarc.composer.groupPicker")
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }

    private func showDropdown() {
        guard let screenFrame = anchorRef.screenFrame() else { return }
        isOpen = true
        let cs = colorScheme
        let current = selection
        let existingID: UUID? = {
            if case .existing(let id) = current { return id }
            return nil
        }()
        let options: [CardGroupOption]
        if let targetSessionID = effectiveSessionID {
            options = CardGroupMenu.options(
                for: targetSessionID,
                persistence: persistence,
                includingGroupID: existingID
            )
        } else {
            options = []
        }

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 200,
            colorScheme: cs,
            anchorWindowLevel: anchorRef.windowLevel(),
            onDismiss: { isOpen = false }
        ) {
            CardGroupDropdownPanel(
                options: options,
                currentSelection: current,
                isComposer: true,
                colorScheme: cs,
                onSelect: { newSelection in
                    applySelection(newSelection)
                    DropdownPanelController.shared.dismiss()
                }
            )
        }
    }

    private func applySelection(_ newSelection: CardGroupSelection) {
        if mode == .create {
            selection = newSelection
            return
        }
        guard let comment else {
            selection = newSelection
            return
        }
        let liveComment = persistence.appState.comments.first(where: { $0.id == comment.id }) ?? comment
        selection = CardGroupMenu.assign(liveComment, to: newSelection)
    }

    // MARK: - Colors

    private var textColor: Color {
        if isOpen || isActiveSelection {
            return Color.remarcPrimary(for: colorScheme)
        }
        return .primary.opacity(0.6)
    }

    private var chevronColor: Color {
        if isOpen || isActiveSelection {
            return Color.remarcPrimary(for: colorScheme).opacity(0.8)
        } else if isHovered {
            return .primary.opacity(0.6)
        } else {
            return .primary.opacity(0.45)
        }
    }

    private var backgroundColor: Color {
        if isOpen {
            return Color.remarcPrimary(for: colorScheme).opacity(0.14)
        } else if isActiveSelection {
            return Color.remarcPrimary(for: colorScheme).opacity(isHovered ? 0.14 : 0.09)
        } else if isHovered {
            return .primary.opacity(0.08)
        } else {
            return .primary.opacity(0.04)
        }
    }

    private var borderColor: Color {
        if isOpen {
            return Color.remarcPrimary(for: colorScheme).opacity(0.35)
        } else if isActiveSelection {
            return Color.remarcPrimary(for: colorScheme).opacity(isHovered ? 0.30 : 0.18)
        } else if isHovered {
            return .primary.opacity(0.12)
        } else {
            return .primary.opacity(0.08)
        }
    }
}

// MARK: - Shared Card Group Dropdown Panel

struct CardGroupDropdownPanel: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let options: [CardGroupOption]
    let currentSelection: CardGroupSelection
    let isComposer: Bool
    let colorScheme: ColorScheme
    let onSelect: (CardGroupSelection) -> Void

    @State private var isCreatingInline = false
    @State private var newGroupName = ""
    @FocusState private var isInlineFieldFocused: Bool

    private var showsFirstRow: Bool {
        if isComposer { return true }
        return currentSelection != .none
    }

    private var selectedGroupID: UUID? {
        if case .existing(let id) = currentSelection { return id }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsFirstRow {
                CardGroupSimpleOptionRow(
                    title: isComposer ? L10n.tr("No group") : L10n.tr("Remove from group"),
                    isSelected: isComposer && currentSelection == .none,
                    isDestructiveStyle: !isComposer,
                    colorScheme: colorScheme,
                    onSelect: { onSelect(.none) }
                )
                .frame(height: 28)

                if !options.isEmpty {
                    Divider()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
            }

            if !options.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(options) { option in
                            CardGroupOptionRow(
                                option: option,
                                isSelected: option.group.id == selectedGroupID,
                                colorScheme: colorScheme,
                                onSelect: { onSelect(.existing(option.group.id)) }
                            )
                            .frame(height: 28)
                        }
                    }
                }
                .frame(height: min(CGFloat(options.count) * 28, 224))
            }

            if showsFirstRow || !options.isEmpty {
                Divider()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
            }

            if isCreatingInline {
                inlineNewGroupField
            } else {
                NewCardGroupRow(colorScheme: colorScheme) {
                    startInlineCreation()
                }
                .frame(height: 28)
            }
        }
        .padding(5)
        .frame(width: 200)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.remarcDropdownBackground(for: colorScheme))
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(.primary.opacity(0.15), lineWidth: 0.5)
        )
    }

    private var inlineNewGroupField: some View {
        TextField(L10n.tr("Group name"), text: $newGroupName)
            .font(.system(size: 12))
            .textFieldStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.remarcPrimary(for: colorScheme).opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.remarcPrimary(for: colorScheme).opacity(0.35), lineWidth: 0.5)
            )
            .focused($isInlineFieldFocused)
            .onSubmit {
                commitInlineCreation()
            }
            .onExitCommand {
                cancelInlineCreation()
            }
            .onAppear {
                DropdownPanelController.shared.makeKey()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    isInlineFieldFocused = true
                }
            }
    }

    private func startInlineCreation() {
        newGroupName = ""
        isCreatingInline = true
    }

    private func commitInlineCreation() {
        guard let name = CardGroup.normalizedName(newGroupName) else {
            cancelInlineCreation()
            return
        }
        isCreatingInline = false
        newGroupName = ""
        onSelect(.new(name: name))
    }

    private func cancelInlineCreation() {
        isCreatingInline = false
        newGroupName = ""
    }
}

private struct CardGroupSimpleOptionRow: View {
    let title: String
    let isSelected: Bool
    let isDestructiveStyle: Bool
    let colorScheme: ColorScheme
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                if isDestructiveStyle {
                    Image(systemName: "rectangle.stack.badge.minus")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                } else {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                        .frame(width: 14)
                        .opacity(isSelected ? 1 : 0)
                }
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(rowBackground)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }

    private var rowBackground: Color {
        if isHovered {
            return Color.remarcPrimary(for: colorScheme).opacity(0.15)
        } else if isSelected {
            return Color.remarcPrimary(for: colorScheme).opacity(0.06)
        } else {
            return .clear
        }
    }
}

private struct CardGroupOptionRow: View {
    let option: CardGroupOption
    let isSelected: Bool
    let colorScheme: ColorScheme
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                    .frame(width: 14)
                    .opacity(isSelected ? 1 : 0)
                Text(option.group.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text("\(option.unresolvedCount) · \(option.statusLabel)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(rowBackground)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }

    private var rowBackground: Color {
        if isHovered {
            return Color.remarcPrimary(for: colorScheme).opacity(0.15)
        } else if isSelected {
            return Color.remarcPrimary(for: colorScheme).opacity(0.06)
        } else {
            return .clear
        }
    }
}

private struct NewCardGroupRow: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let colorScheme: ColorScheme
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                    .frame(width: 14)
                Text(L10n.tr("New Group\u{2026}"))
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHovered ? Color.remarcPrimary(for: colorScheme).opacity(0.15) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
    }
}
