import CoreLocalization
import CoreTheme
import CoreUI
import FeatureComments
import SwiftUI

struct StatusPickerPill: View {
    @ObservedObject private var localization = LocalizationManager.shared
    @Binding var selectedStatus: CommentStatus
    let mode: Mode
    let comment: Comment?

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var isOpen = false
    @State private var anchorRef = AnchorViewRef()

    enum Mode {
        /// Creating a new comment — picks the initial status saved with the draft.
        case create
        /// Editing an existing comment — updates the comment's status immediately.
        case edit
    }

    private var availableStatuses: [CommentStatus] {
        mode == .create ? CommentStatus.creationCases : CommentStatus.allCases
    }

    private var statusColor: Color {
        CommentStatus.color(for: selectedStatus, colorScheme: colorScheme)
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
                Image(systemName: selectedStatus.iconName)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(selectedStatus.label)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .medium))
                    .opacity(isHovered || isOpen ? 0.85 : 0.55)
            }
            .foregroundStyle(statusColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(statusColor.opacity(isOpen ? 0.18 : (isHovered ? 0.15 : 0.10)))
            )
            .overlay(
                Capsule()
                    .strokeBorder(statusColor.opacity(isOpen ? 0.35 : (isHovered ? 0.22 : 0.14)), lineWidth: 0.5)
            )
            .contentShape(Capsule())
            .overlay(DropdownAnchor(ref: anchorRef))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(L10n.tr("Change status"))
        .accessibilityLabel(L10n.tr("Change status"))
        .accessibilityValue(selectedStatus.label)
        .accessibilityIdentifier("remarc.composer.statusPicker")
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
        let statuses = availableStatuses
        let current = selectedStatus

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 130,
            colorScheme: cs,
            anchorWindowLevel: anchorRef.windowLevel(),
            onDismiss: { isOpen = false }
        ) {
            StatusDropdownPanel(
                statuses: statuses,
                currentStatus: current,
                colorScheme: cs
            ) { newStatus in
                selectStatus(newStatus)
                DropdownPanelController.shared.dismiss()
            }
        }
    }

    private func selectStatus(_ newStatus: CommentStatus) {
        if mode == .create {
            selectedStatus = newStatus
            return
        }

        guard newStatus != selectedStatus, let comment else { return }
        selectedStatus = newStatus
        AppServices.shared.comments.setCommentStatus(comment.id, to: newStatus)
    }
}
