import AppKit
import CoreLocalization
import CoreTheme
import CoreUI
import FeatureComments
import SwiftUI

// MARK: - Tray Actions

struct CardGroupTrayActions {
    let onCopyGroup: ([Comment]) -> Void
    let onCopyAndStart: ([Comment]) -> Void
    let onCopyAndComplete: ([Comment]) -> Void
    let onSetStatus: ([Comment], CommentStatus) -> Void
    let onRename: (UUID, String) -> Void
    let onDissolve: (CardGroup) -> Void
}

// MARK: - Collapsed Card Group Tray

struct CardGroupTrayView<CardContent: View>: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let group: CardGroup
    let comments: [Comment]
    let status: CommentStatus
    let colorScheme: ColorScheme
    let isRenaming: Bool
    var isDropHighlighted: Bool = false
    var dropPrompt: String? = nil
    var isHeaderDragging: Bool = false
    let actions: CardGroupTrayActions
    let onStartRename: () -> Void
    let onEndRename: () -> Void
    let onHoverTray: (Bool) -> Void
    let onStatusMenuOpenChanged: (Bool) -> Void
    let onDragHeader: () -> NSItemProvider
    @ViewBuilder let cardView: (Comment) -> CardContent

    @State private var isHovered = false
    @State private var isStatusMenuOpen = false

    private var statusColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    private var edgeLayerCount: Int {
        min(max(comments.count - 1, 0), 2)
    }

    private var showHeaderActions: Bool {
        isHovered || isStatusMenuOpen || isRenaming
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardGroupTrayHeader(
                group: group,
                count: comments.count,
                status: status,
                colorScheme: colorScheme,
                showActions: showHeaderActions,
                isRenaming: isRenaming,
                onCopyGroup: { actions.onCopyGroup(comments) },
                onCopyAndStart: { actions.onCopyAndStart(comments) },
                onCopyAndComplete: { actions.onCopyAndComplete(comments) },
                onSetStatus: { newStatus in actions.onSetStatus(comments, newStatus) },
                onStartRename: onStartRename,
                onCommitRename: { newName in
                    actions.onRename(group.id, newName)
                    onEndRename()
                },
                onCancelRename: onEndRename,
                onDissolve: { actions.onDissolve(group) },
                onStatusMenuOpenChanged: { open in
                    isStatusMenuOpen = open
                    onStatusMenuOpenChanged(open)
                },
                onDragHeader: onDragHeader
            )

            if let first = comments.first {
                cardView(first)
                    .background {
                        if edgeLayerCount >= 1 {
                            paperEdgeShape(inset: 7, offsetY: 5, opacityScale: 1.0)
                        }
                    }
                    .background {
                        if edgeLayerCount >= 2 {
                            paperEdgeShape(inset: 14, offsetY: 10, opacityScale: 0.85)
                        }
                    }
                    .padding(.bottom, CGFloat(edgeLayerCount) * 5)
            }

            if let dropPrompt {
                CardGroupDropPromptBar(text: dropPrompt, tint: statusColor, colorScheme: colorScheme)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .opacity(isHeaderDragging ? 0.4 : 1)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.remarcCardGroupTrayFill(for: colorScheme, tint: statusColor, hovered: isHovered || isDropHighlighted))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Color.remarcCardGroupTrayBorder(for: colorScheme, tint: statusColor, highlighted: isDropHighlighted),
                    lineWidth: isDropHighlighted ? 1.5 : 1
                )
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
            onHoverTray(hovering)
        }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isDropHighlighted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("remarc.board.groupTray.\(group.id.uuidString)")
    }

    private func paperEdgeShape(inset: CGFloat, offsetY: CGFloat, opacityScale: Double) -> some View {
        RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
            .fill(Color.remarcCommentCardSurface(for: colorScheme).opacity(opacityScale))
            .overlay(
                RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(0.12 * opacityScale)
                            : Color.black.opacity(0.06 * opacityScale),
                        lineWidth: 0.5
                    )
            )
            .padding(.horizontal, inset)
            .offset(y: offsetY)
            .allowsHitTesting(false)
    }
}

// MARK: - Expanded Floating Card Group Overlay

struct CardGroupTrayOverlayView<CardContent: View>: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let group: CardGroup
    let comments: [Comment]
    let status: CommentStatus
    let colorScheme: ColorScheme
    let maxHeight: CGFloat
    let isRenaming: Bool
    var isDropHighlighted: Bool = false
    var dropPrompt: String? = nil
    let actions: CardGroupTrayActions
    let onStartRename: () -> Void
    let onEndRename: () -> Void
    let onHoverOverlay: (Bool) -> Void
    let onStatusMenuOpenChanged: (Bool) -> Void
    let onDragHeader: () -> NSItemProvider
    let onMeasuredHeight: (CGFloat) -> Void
    @ViewBuilder let cardView: (Comment) -> CardContent

    @State private var naturalCardsHeight: CGFloat = 0

    private var statusColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    private var headerAndChromeHeight: CGFloat {
        // Header (32) + vertical padding (10) + spacing (6) + optional drop prompt (34)
        48 + (dropPrompt != nil ? 36 : 0)
    }

    private var maxCardsHeight: CGFloat {
        max(60, maxHeight - headerAndChromeHeight)
    }

    private var needsScrolling: Bool {
        naturalCardsHeight > maxCardsHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardGroupTrayHeader(
                group: group,
                count: comments.count,
                status: status,
                colorScheme: colorScheme,
                showActions: true,
                isRenaming: isRenaming,
                onCopyGroup: { actions.onCopyGroup(comments) },
                onCopyAndStart: { actions.onCopyAndStart(comments) },
                onCopyAndComplete: { actions.onCopyAndComplete(comments) },
                onSetStatus: { newStatus in actions.onSetStatus(comments, newStatus) },
                onStartRename: onStartRename,
                onCommitRename: { newName in
                    actions.onRename(group.id, newName)
                    onEndRename()
                },
                onCancelRename: onEndRename,
                onDissolve: { actions.onDissolve(group) },
                onStatusMenuOpenChanged: onStatusMenuOpenChanged,
                onDragHeader: onDragHeader
            )

            Group {
                if needsScrolling {
                    ScrollView {
                        cardsStack
                            .background(MouseWheelScrolling(commentIDs: comments.map(\.id)))
                    }
                    .scrollIndicators(.never)
                    .background(ScrollerHider())
                    .frame(height: maxCardsHeight)
                } else {
                    cardsStack
                }
            }

            if let dropPrompt {
                CardGroupDropPromptBar(text: dropPrompt, tint: statusColor, colorScheme: colorScheme)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.remarcCardGroupTrayOverlayBackground(for: colorScheme))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.remarcCardGroupTrayFill(for: colorScheme, tint: statusColor, hovered: true))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Color.remarcCardGroupTrayBorder(for: colorScheme, tint: statusColor, highlighted: isDropHighlighted),
                    lineWidth: isDropHighlighted ? 1.5 : 1
                )
                .allowsHitTesting(false)
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.16),
            radius: 14,
            y: 6
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06),
            radius: 3,
            y: 1
        )
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { onMeasuredHeight(geo.size.height) }
                    .onRemarcChange(of: geo.size.height) { newHeight in
                        onMeasuredHeight(newHeight)
                    }
            }
        )
        .onHover { hovering in
            onHoverOverlay(hovering)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("remarc.board.groupOverlay.\(group.id.uuidString)")
    }

    private var cardsStack: some View {
        VStack(spacing: 8) {
            ForEach(comments) { comment in
                cardView(comment)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { naturalCardsHeight = geo.size.height }
                    .onRemarcChange(of: geo.size.height) { newHeight in
                        naturalCardsHeight = newHeight
                    }
            }
        )
    }
}

// MARK: - Tray Header

struct CardGroupTrayHeader: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let group: CardGroup
    let count: Int
    let status: CommentStatus
    let colorScheme: ColorScheme
    let showActions: Bool
    let isRenaming: Bool
    let onCopyGroup: () -> Void
    let onCopyAndStart: () -> Void
    let onCopyAndComplete: () -> Void
    let onSetStatus: (CommentStatus) -> Void
    let onStartRename: () -> Void
    let onCommitRename: (String) -> Void
    let onCancelRename: () -> Void
    let onDissolve: () -> Void
    let onStatusMenuOpenChanged: (Bool) -> Void
    let onDragHeader: () -> NSItemProvider

    @ObservedObject private var persistence = AppServices.shared.comments
    @State private var isCopyHovered = false
    @State private var isStartHovered = false
    @State private var isMoreHovered = false

    private var statusColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    var body: some View {
        headerContent
            .frame(height: 32)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .modifier(TrayHeaderDragModifier(enabled: !isRenaming, provider: onDragHeader))
    }

    private var headerContent: some View {
        HStack(spacing: 5) {
            Image(systemName: "square.stack")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(statusColor)

            if isRenaming {
                InlineGroupNameField(
                    initialName: group.name,
                    onCommit: onCommitRename,
                    onCancel: onCancelRename
                )
                .frame(minWidth: 60, maxWidth: .infinity, minHeight: 20, maxHeight: 22)
            } else {
                Text(group.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(group.name)
                    .onTapGesture(count: 2) {
                        onStartRename()
                    }
            }

            Text("\(count)")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(statusColor)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 16)
                .background(
                    Capsule().fill(statusColor.opacity(colorScheme == .dark ? 0.16 : 0.12))
                )
                .fixedSize()

            Spacer(minLength: 4)

            if showActions && !isRenaming {
                Button(action: onCopyGroup) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isCopyHovered ? statusColor : Color.remarcIconRest(for: colorScheme))
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.remarcToolbarButtonSurface(for: colorScheme, highlighted: isCopyHovered))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("Copy this group"))
                .accessibilityLabel(L10n.tr("Copy this group"))
                .onHover { isCopyHovered = $0 }
                .fixedSize()

                if status == .open {
                    Button(action: onCopyAndStart) {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9, weight: .semibold))
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.remarcButtonBase(for: colorScheme))
                                .overlay {
                                    if isStartHovered {
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(Color.white.opacity(0.08))
                                    }
                                }
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(persistence.taskCompletionInFlight)
                    .help(L10n.tr("Copy and Start"))
                    .accessibilityLabel(L10n.tr("Copy and Start"))
                    .onHover { isStartHovered = $0 }
                    .fixedSize()
                }
            }

            CardGroupStatusPill(
                status: status,
                count: count,
                colorScheme: colorScheme,
                onSelectStatus: onSetStatus,
                onOpenChanged: onStatusMenuOpenChanged
            )
            .fixedSize()

            if showActions && !isRenaming {
                Menu {
                    Button(action: onStartRename) {
                        Label(L10n.tr("Rename group"), systemImage: "pencil")
                    }

                    Button(action: onCopyGroup) {
                        Label(L10n.tr("Copy this group"), systemImage: "doc.on.doc")
                    }

                    if status == .open {
                        Button(action: onCopyAndComplete) {
                            Label(L10n.tr("Copy and Complete"), systemImage: "checkmark.circle")
                        }
                        .disabled(persistence.taskCompletionInFlight)

                        Button(action: onCopyAndStart) {
                            Label(L10n.tr("Copy and Start"), systemImage: "play.fill")
                        }
                        .disabled(persistence.taskCompletionInFlight)
                    }

                    Divider()

                    Button(role: .destructive, action: onDissolve) {
                        Label(L10n.tr("Ungroup (cards are kept)"), systemImage: "rectangle.stack.badge.minus")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isMoreHovered ? statusColor : Color.remarcIconRest(for: colorScheme))
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.remarcToolbarButtonSurface(for: colorScheme, highlighted: isMoreHovered))
                        )
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L10n.tr("More group actions"))
                .accessibilityLabel(L10n.tr("More group actions"))
                .onHover { isMoreHovered = $0 }
            }
        }
    }
}

private struct TrayHeaderDragModifier: ViewModifier {
    let enabled: Bool
    let provider: () -> NSItemProvider

    func body(content: Content) -> some View {
        if enabled {
            content.onDrag(provider)
        } else {
            content
        }
    }
}

// MARK: - Group Status Pill & Dropdown

private struct CardGroupStatusPill: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let status: CommentStatus
    let count: Int
    let colorScheme: ColorScheme
    let onSelectStatus: (CommentStatus) -> Void
    let onOpenChanged: (Bool) -> Void

    @State private var isHovered = false
    @State private var isOpen = false
    @State private var anchorRef = AnchorViewRef()

    private var statusColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    var body: some View {
        Button {
            if isOpen {
                DropdownPanelController.shared.dismiss()
            } else {
                showDropdown()
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(status.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.primary.opacity(isHovered || isOpen ? 0.75 : 0.45))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Color.remarcCardGroupStatusPillFill(for: colorScheme, hovered: isHovered || isOpen))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        statusColor.opacity(isOpen ? 0.45 : (isHovered ? 0.30 : 0.16)),
                        lineWidth: 0.5
                    )
            )
            .contentShape(Capsule())
            .overlay(DropdownAnchor(ref: anchorRef))
        }
        .buttonStyle(.plain)
        .help(L10n.tr("Group status"))
        .accessibilityLabel(L10n.tr("Group status"))
        .accessibilityValue(status.label)
        .onHover { isHovered = $0 }
    }

    private func showDropdown() {
        guard let screenFrame = anchorRef.screenFrame() else { return }
        isOpen = true
        onOpenChanged(true)
        let cs = colorScheme
        let current = status
        let fragmentCount = count

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 172,
            colorScheme: cs,
            anchorWindowLevel: anchorRef.windowLevel(),
            onDismiss: {
                isOpen = false
                onOpenChanged(false)
            }
        ) {
            CardGroupStatusDropdownPanel(
                count: fragmentCount,
                currentStatus: current,
                colorScheme: cs
            ) { newStatus in
                DropdownPanelController.shared.dismiss()
                guard newStatus != current else { return }
                onSelectStatus(newStatus)
            }
        }
    }
}

private struct CardGroupStatusDropdownPanel: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let count: Int
    let currentStatus: CommentStatus
    let colorScheme: ColorScheme
    let onSelect: (CommentStatus) -> Void

    private static let orderedStatuses: [CommentStatus] = [
        .open, .inProgress, .deferred, .reusable, .resolved
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("Set \(count) cards in this group to"))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.top, 4)
                .padding(.bottom, 5)

            Divider()
                .padding(.horizontal, 4)
                .padding(.bottom, 3)

            ForEach(Self.orderedStatuses, id: \.self) { status in
                CardGroupStatusOptionRow(
                    status: status,
                    isSelected: status == currentStatus,
                    colorScheme: colorScheme,
                    onSelect: { onSelect(status) }
                )
            }
        }
        .padding(5)
        .frame(width: 172)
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
}

private struct CardGroupStatusOptionRow: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let status: CommentStatus
    let isSelected: Bool
    let colorScheme: ColorScheme
    let onSelect: () -> Void
    @State private var isHovered = false

    private var statusColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: status.iconName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(statusColor)
                Text(status.label)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                }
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
        .onHover { isHovered = $0 }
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

// MARK: - Drop Prompt Bar

struct CardGroupDropPromptBar: View {
    let text: String
    let tint: Color
    let colorScheme: ColorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(tint)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        tint.opacity(0.75),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Inline Group Name Editor (Select-All on Focus)

private struct InlineGroupNameField: NSViewRepresentable {
    let initialName: String
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: initialName)
        field.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.9)
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.delegate = context.coordinator

        Task { @MainActor in
            MenuBarPopoverController.shared.makeKey()
            field.window?.makeFirstResponder(field)
            field.selectText(nil)
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onCommit: (String) -> Void
        var onCancel: () -> Void
        private var didFinish = false

        init(onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                finish(commit: true, text: control.stringValue)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                finish(commit: false, text: "")
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            finish(commit: true, text: field.stringValue)
        }

        private func finish(commit: Bool, text: String) {
            guard !didFinish else { return }
            didFinish = true
            if commit, CardGroup.normalizedName(text) != nil {
                onCommit(text)
            } else {
                onCancel()
            }
        }
    }
}
