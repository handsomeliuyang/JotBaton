import CoreLocalization
import CoreTheme
import CoreUI
import FeatureComments
import SwiftUI

struct StatusDotView: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let comment: Comment
    var compact: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var isOpen = false
    @State private var anchorRef = AnchorViewRef()

    private var statusColor: Color {
        CommentStatus.color(for: comment.status, colorScheme: colorScheme)
    }

    var body: some View {
        Button {
            if isOpen {
                DropdownPanelController.shared.dismiss()
            } else {
                showDropdown()
            }
        } label: {
            HStack(spacing: compact ? 3 : 4) {
                Image(systemName: comment.status.iconName)
                    .font(.system(size: 9, weight: .semibold))
                Text(comment.status.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .opacity(isHovered || isOpen ? 0.8 : 0.45)
            }
            .foregroundStyle(statusColor)
            .padding(.horizontal, compact ? 6 : 7)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(statusColor.opacity(isHovered || isOpen ? 0.18 : 0.10))
            )
            .contentShape(Capsule())
            .overlay(DropdownAnchor(ref: anchorRef))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: comment.status)
        .accessibilityLabel(L10n.tr("Change status"))
        .accessibilityValue(comment.status.label)
        .help(comment.status == .reusable
              ? L10n.tr("Copy it from the card when needed; not included when starting")
              : comment.status == .resolved ? (comment.resolutionSummary ?? L10n.tr("Change status")) : L10n.tr("Change status"))
    }

    private func showDropdown() {
        guard let screenFrame = anchorRef.screenFrame() else { return }
        isOpen = true
        let cs = colorScheme
        let commentID = comment.id

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 130,
            colorScheme: cs,
            anchorWindowLevel: anchorRef.windowLevel(),
            onDismiss: { isOpen = false }
        ) {
            StatusDropdownPanel(
                currentStatus: comment.status,
                colorScheme: cs
            ) { newStatus in
                AppServices.shared.comments.setCommentStatus(commentID, to: newStatus)
                DropdownPanelController.shared.dismiss()
            }
        }
    }
}

// MARK: - Dropdown Panel

struct StatusDropdownPanel: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let statuses: [CommentStatus]
    let currentStatus: CommentStatus
    let colorScheme: ColorScheme
    let onSelect: (CommentStatus) -> Void

    init(
        statuses: [CommentStatus] = CommentStatus.allCases,
        currentStatus: CommentStatus,
        colorScheme: ColorScheme,
        onSelect: @escaping (CommentStatus) -> Void
    ) {
        self.statuses = statuses
        self.currentStatus = currentStatus
        self.colorScheme = colorScheme
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(statuses, id: \.self) { status in
                StatusOptionRow(
                    status: status,
                    isSelected: status == currentStatus,
                    colorScheme: colorScheme,
                    onSelect: { onSelect(status) }
                )
            }
        }
        .padding(5)
        .frame(width: 130)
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

private struct StatusOptionRow: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let status: CommentStatus
    let isSelected: Bool
    let colorScheme: ColorScheme
    let onSelect: () -> Void
    @State private var isHovered = false

    private var dotColor: Color {
        CommentStatus.color(for: status, colorScheme: colorScheme)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: status.iconName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(dotColor)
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
        .help(status == .reusable
              ? L10n.tr("Copy it from the card when needed; not included when starting")
              : status.label)
        .onHover { hovering in
            isHovered = hovering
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
