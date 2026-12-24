import CoreLocalization
import CorePlatform
import CoreTheme
import CoreUI
import FeatureCapture
import FeatureComments
import FeatureIntegrations
import FeatureSettings
import SwiftUI

struct TypeLabelStyle: LabelStyle {
    let colorScheme: ColorScheme

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .foregroundStyle(Color.remarcPrimary(for: colorScheme))
            configuration.title
                .foregroundStyle(.primary.opacity(0.6))
        }
    }
}

enum CardLayout: Equatable, Sendable {
    case inline
    case stacked
}

struct CommentCardView: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let comment: Comment
    var isFocused: Bool = false
    /// Active search terms; matches are highlighted in the reference and body.
    var searchTerms: [String] = []
    var layout: CardLayout = .inline
    var showsStatus: Bool = true
    var onBeforeOpenEditor: (() -> Void)? = nil

    @ObservedObject private var persistence = AppServices.shared.comments
    @ObservedObject private var settings = SettingsManager.shared
    @State private var isHovered: Bool = false
    @State private var showDeleteConfirmation: Bool = false
    @State private var isMoveDropdownOpen: Bool = false
    @State private var moveAnchorRef = AnchorViewRef()
    @State private var isGroupDropdownOpen: Bool = false
    @State private var groupAnchorRef = AnchorViewRef()
    @State private var isWebhookDropdownOpen: Bool = false
    @State private var webhookAnchorRef = AnchorViewRef()
    @State private var isResolvedExpanded = false
    @State private var stackedThumbnailWidth: CGFloat = 240
    @Environment(\.colorScheme) private var colorScheme

    private var showActions: Bool {
        isHovered || isFocused || showDeleteConfirmation || isMoveDropdownOpen || isGroupDropdownOpen || isWebhookDropdownOpen
    }

    private var activeCardGroup: CardGroup? {
        persistence.activeCardGroup(for: comment)
    }

    private var enabledWebhooks: [Webhook] { settings.webhooks.filter(\.isEnabled) }

    private var isCollapsed: Bool { comment.status == .resolved && !isResolvedExpanded }

    private var leadMedia: CardMediaPolicy.LeadMedia? {
        CardMediaPolicy.leadImage(for: comment)
    }

    private var leadImagePath: String? {
        leadMedia?.imagePath
    }

    private var extraImageCount: Int {
        leadMedia?.extraImageCount ?? 0
    }

    private var collapsedSummary: String {
        let fallback = comment.type.displayText == nil ? comment.type.displayName : comment.truncatedTypeLabel
        let text = comment.meaningfulCommentText ?? fallback
        let firstLine = text.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? text
        let summary = firstLine.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return summary.isEmpty ? comment.type.displayName : summary
    }

    var body: some View {
        let contentHorizontalPadding: CGFloat = layout == .stacked ? 10 : 12
        VStack(alignment: .leading, spacing: 0) {
            headerView
                .padding(.horizontal, contentHorizontalPadding)
                .padding(.top, 7)
                .padding(.bottom, 4)

            VStack(alignment: .leading, spacing: 8) {
                if isCollapsed {
                    Text(highlighted(collapsedSummary))
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if layout == .stacked {
                    if let imagePath = leadImagePath {
                        stackedLeadThumbnailView(imagePath: imagePath)
                    }
                    contextBadges
                    textReferenceView(quoteLineLimit: 2, trailingPadding: 0)
                    if let commentText = comment.meaningfulCommentText {
                        commentTextView(commentText, lineLimit: 4)
                    }
                } else if let imagePath = leadImagePath {
                    HStack(alignment: .top, spacing: 10) {
                        leadThumbnailView(imagePath: imagePath)
                        VStack(alignment: .leading, spacing: 6) {
                            contextBadges
                            textReferenceView(quoteLineLimit: 2, trailingPadding: 0)
                            if let commentText = comment.meaningfulCommentText {
                                commentTextView(commentText, lineLimit: 4)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    contextBadges
                    textReferenceView(quoteLineLimit: 2, trailingPadding: 12)
                    if let commentText = comment.meaningfulCommentText {
                        commentTextView(commentText, lineLimit: 3)
                    }
                }
            }
            .padding(.horizontal, contentHorizontalPadding)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous))
        .modifier(CardSurfaceModifier(isHovered: isHovered))
        .contentShape(RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous))
        .onTapGesture {
            onBeforeOpenEditor?()
            FloatingEditorController.shared.showForEdit(comment: comment)
        }
        .help(L10n.tr("Open details"))
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L10n.tr("Open details")) {
            onBeforeOpenEditor?()
            FloatingEditorController.shared.showForEdit(comment: comment)
        }
        .contextMenu {
            Button {
                FloatingEditorController.shared.showForEdit(comment: comment)
            } label: {
                Label(L10n.tr("Edit"), systemImage: "pencil")
            }

            Divider()

            Menu {
                ForEach(persistence.activeSessions) { session in
                    Button {
                        SessionMoveDropdown.move(comment, to: session.id)
                    } label: {
                        if session.id == comment.sessionID {
                            Label(SessionMoveDropdown.displayName(for: session), systemImage: "checkmark")
                        } else {
                            Text(SessionMoveDropdown.displayName(for: session))
                        }
                    }
                    .disabled(session.id == comment.sessionID)
                }

                Divider()

                Button {
                    SessionMoveDropdown.promptNewSessionAndMove(comment)
                } label: {
                    Label(L10n.tr("New Session\u{2026}"), systemImage: "plus")
                }
            } label: {
                Label(L10n.tr("Move to\u{2026}"), systemImage: "folder")
            }

            Menu {
                let groupOptions = CardGroupMenu.options(
                    for: comment.sessionID,
                    persistence: persistence,
                    includingGroupID: activeCardGroup?.id
                )
                ForEach(groupOptions) { option in
                    Button {
                        _ = CardGroupMenu.assign(comment, to: .existing(option.group.id))
                    } label: {
                        let label = "\(option.group.name) (\(option.unresolvedCount) · \(option.statusLabel))"
                        if option.group.id == activeCardGroup?.id {
                            Label(label, systemImage: "checkmark")
                        } else {
                            Text(label)
                        }
                    }
                }

                if !groupOptions.isEmpty {
                    Divider()
                }

                Button {
                    CardGroupMenu.promptNewGroupAndAssign(comment)
                } label: {
                    Label(L10n.tr("New Group\u{2026}"), systemImage: "plus")
                }
            } label: {
                Label(L10n.tr("Add to group"), systemImage: "square.stack")
            }

            if activeCardGroup != nil {
                Button {
                    _ = CardGroupMenu.assign(comment, to: .none)
                } label: {
                    Label(L10n.tr("Remove from group"), systemImage: "rectangle.stack.badge.minus")
                }
            }

            Divider()

            Button {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(comment.shortID, forType: .string)
                ToastManager.shared.show(L10n.tr("ID copied"))
            } label: {
                Label(L10n.tr("Copy ID"), systemImage: "number")
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .onRemarcChange(of: comment.status) { _ in
            // Newly resolved cards collapse; reopening always reveals the body.
            isResolvedExpanded = false
        }
        .animation(.easeInOut(duration: 0.2), value: isCollapsed)
        .animation(.easeInOut(duration: 0.2), value: comment.status)
    }

    // MARK: - Header

    @ViewBuilder
    private var headerView: some View {
        if layout == .stacked {
            stackedHeaderView
        } else {
            inlineHeaderView
        }
    }

    private var stackedHeaderView: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                if showActions {
                    cardActions(compact: true)
                        .fixedSize()
                } else {
                    sourceMetadata
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if comment.status == .reusable {
                SnippetCopyPill(colorScheme: colorScheme) {
                    copyComment()
                }
                .fixedSize()
            }

            if showActions {
                cardGroupButton(size: 20)
            }

            if showsStatus {
                StatusDotView(comment: comment, compact: true)
                    .fixedSize()
            }
        }
        .frame(height: 22)
    }

    private var inlineHeaderView: some View {
        HStack(spacing: 6) {
            if comment.status == .resolved {
                Button {
                    isResolvedExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        sourceMetadata
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? L10n.tr("Expand completed comment") : L10n.tr("Collapse completed comment"))
                .accessibilityLabel(L10n.tr("Completed comment: \(collapsedSummary)"))
                .accessibilityValue(isCollapsed ? L10n.tr("Collapsed") : L10n.tr("Expanded"))
            } else {
                sourceMetadata
                Spacer(minLength: 0)
            }

            if showActions {
                cardActions(compact: false)
                    .fixedSize()
                    .accessibilityHidden(!showActions)
            }

            if comment.status == .reusable {
                SnippetCopyPill(colorScheme: colorScheme) {
                    copyComment()
                }
                .fixedSize()
            }

            if showActions {
                cardGroupButton(size: 22)
            }

            StatusDotView(comment: comment)
                .fixedSize()
        }
        .frame(minHeight: 22)
    }

    private func cardGroupButton(size: CGFloat) -> some View {
        let isGrouped = activeCardGroup != nil
        let tooltip = activeCardGroup.map { L10n.tr("Group: \($0.name)") } ?? L10n.tr("Choose group")
        return cardActionButton(
            icon: "square.stack",
            tooltip: tooltip,
            tint: Color.remarcPrimary(for: colorScheme),
            size: size,
            emphasis: isGrouped ? .tinted : .neutral
        ) {
            if isGroupDropdownOpen {
                DropdownPanelController.shared.dismiss()
            } else {
                isGroupDropdownOpen = true
                CardGroupMenu.show(
                    for: comment,
                    anchor: groupAnchorRef,
                    colorScheme: colorScheme,
                    onDismiss: { isGroupDropdownOpen = false }
                )
            }
        }
        .overlay(DropdownAnchor(ref: groupAnchorRef).allowsHitTesting(false))
        .accessibilityIdentifier("remarc.card.group")
        .fixedSize()
    }

    private var sourceMetadata: some View {
        TimelineView(.periodic(from: .now, by: WorkspaceMetrics.cardTimestampRefreshInterval)) { context in
            Text(metadataText(now: context.date))
                .font(.system(size: 10))
                .foregroundStyle(.primary.opacity(0.55))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(comment.createdAt.interfaceFormatted(date: .abbreviated, time: .shortened))
        }
    }

    @ViewBuilder
    private var contextBadges: some View {
        if let webContext = comment.webContext {
            HStack(spacing: 6) {
                WebContextBadge(webContext: webContext, regionElements: comment.regionElements, colorScheme: colorScheme)
                if let hfCtx = webContext.hyperframesContext, !hfCtx.isEmpty {
                    HyperframesContextBadge(hyperframesContext: hfCtx, colorScheme: colorScheme)
                }
            }
        }
    }

    // MARK: - Media Thumbnail

    private func leadThumbnailView(imagePath: String) -> some View {
        thumbnailView(
            imagePath: imagePath,
            cardFrame: .init(width: 120, minHeight: 56, maxHeight: 90)
        )
    }

    private func stackedLeadThumbnailView(imagePath: String) -> some View {
        thumbnailView(
            imagePath: imagePath,
            cardFrame: .init(width: max(120, stackedThumbnailWidth), minHeight: 56, maxHeight: 120),
            fillWidth: true
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateStackedThumbnailWidth(geo.size.width)
                    }
                    .onRemarcChange(of: geo.size.width) { newWidth in
                        updateStackedThumbnailWidth(newWidth)
                    }
            }
        )
    }

    private func updateStackedThumbnailWidth(_ width: CGFloat) {
        guard width >= 120 else { return }
        let bucket = max(120, ceil(width / 20) * 20)
        guard bucket != stackedThumbnailWidth else { return }
        stackedThumbnailWidth = bucket
    }

    private func thumbnailView(
        imagePath: String,
        cardFrame: ScreenshotThumbnailCache.CardFrame,
        fillWidth: Bool = false
    ) -> some View {
        ScreenshotThumbnailView(
            imagePath: imagePath,
            cardFrame: cardFrame,
            fillWidth: fillWidth
        )
        .modifier(ImagePreviewAffordance())
        .contentShape(Rectangle())
        .onTapGesture {
            ScreenshotPreviewController.shared.show(imagePath: imagePath)
        }
        .overlay(alignment: .bottomTrailing) {
            if extraImageCount > 0 {
                Text("+\(extraImageCount)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.68), in: Capsule())
                    .padding(4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .imageContextMenu(imagePath: imagePath)
    }

    // MARK: - Reference Container

    @ViewBuilder
    private func textReferenceView(quoteLineLimit: Int, trailingPadding: CGFloat) -> some View {
        switch comment.type {
        case .comment(let text):
            TruncatingQuoteText(
                text: highlighted("\u{201C}\(text.replacingOccurrences(of: "\n", with: " "))\u{201D}"),
                accentColor: Color.remarcAccent(for: colorScheme),
                lineLimit: quoteLineLimit
            )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.trailing, trailingPadding)
                .quoteBorder()

        case .webElement(let name, let path):
            // Smart-id fallback: when the React component name is missing or
            // minified, render the text-content-based elementName so the card
            // always has a meaningful label (e.g. "button [Play]").
            let displayName = WebContext.smartLabel(
                componentName: name,
                elementName: comment.webContext?.elementName
            )
            if displayName != nil || path != nil {
                WebElementReferenceView(name: displayName, path: path, colorScheme: colorScheme)
            }

        case .screenshot, .quickNote, .critMode:
            EmptyView()
        }
    }

    // MARK: - Comment Text

    private func commentTextView(_ commentText: String, lineLimit: Int) -> some View {
        Text(highlighted(commentText))
            .font(.system(size: 13))
            .foregroundStyle(.primary)
            .lineLimit(lineLimit)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Metadata + Actions

    private func metadataText(now: Date) -> String {
        let date = comment.createdAt.remarcCompactTimestamp(
            dateFormat: settings.exportDateFormat,
            use24Hour: settings.timeFormat.use24Hour,
            now: now
        )
        var text: String
        if let app = appDisplayName(for: comment) {
            text = "\(app) · \(date)"
        } else {
            text = date
        }
        if layout == .inline, let group = activeCardGroup {
            text += " · \(group.name)"
        }
        return text
    }

    private func copyComment() {
        if ExportManager.shared.copyCommentToClipboard(comment) != nil {
            ToastManager.shared.show(L10n.tr("Copied to clipboard"))
        } else {
            ToastManager.shared.show(L10n.tr("Couldn’t copy comment"))
        }
    }

    private func copyAndCompleteComment() {
        guard !persistence.taskCompletionInFlight else { return }
        let target = comment
        let store = persistence
        Task { @MainActor in
            switch await ExportManager.shared.copyCommentAndComplete(target) {
            case .nothingToCopy:
                return
            case .copyFailed:
                ToastManager.shared.show(L10n.tr("Copy failed; status unchanged"))
            case .completionFailed(_, let error):
                ToastManager.shared.show(error.userMessage)
            case .completed(_, let receipt):
                guard receipt.count > 0 else {
                    ToastManager.shared.show(L10n.tr("Copied to clipboard"))
                    return
                }
                ToastManager.shared.show(
                    L10n.tr("Copied; marked completed"),
                    undo: {
                        Task { @MainActor in
                            switch await store.undoCompletion(receipt) {
                            case .failure(let error):
                                ToastManager.shared.show(error.userMessage)
                            case .success(let count):
                                if count == 0 {
                                    ToastManager.shared.show(L10n.tr("Tasks or their session changed; nothing was undone"))
                                } else {
                                    ToastManager.shared.show(L10n.tr("Undid completion for \(count) task\(count == 1 ? "" : "s")"))
                                }
                            }
                        }
                    },
                    duration: 5
                )
            }
        }
    }

    private func completeComment() {
        guard !persistence.taskCompletionInFlight else { return }
        let sessionID = comment.sessionID
        let commentID = comment.id
        let store = persistence
        Task { @MainActor in
            switch await store.completeComments(
                in: sessionID,
                scope: .inProgress,
                commentIDs: [commentID]
            ) {
            case .failure(let error):
                ToastManager.shared.show(error.userMessage)
            case .success(let receipt):
                guard receipt.count > 0 else { return }
                ToastManager.shared.show(
                    L10n.tr("Completed \(receipt.count) task\(receipt.count == 1 ? "" : "s")"),
                    undo: {
                        Task { @MainActor in
                            switch await store.undoCompletion(receipt) {
                            case .failure(let error):
                                ToastManager.shared.show(error.userMessage)
                            case .success(let count):
                                if count == 0 {
                                    ToastManager.shared.show(L10n.tr("Tasks or their session changed; nothing was undone"))
                                } else {
                                    ToastManager.shared.show(L10n.tr("Undid completion for \(count) task\(count == 1 ? "" : "s")"))
                                }
                            }
                        }
                    },
                    duration: 5
                )
            }
        }
    }

    private func cardActions(compact: Bool) -> some View {
        let buttonSize: CGFloat = compact ? 20 : 22
        let spacing: CGFloat = compact ? 2 : 4
        let copyEmphasis: CardActionButton.Emphasis = compact ? .tinted : .neutral
        let deferredReturnEmphasis: CardActionButton.Emphasis = compact ? .softFill : .neutral
        let dangerEmphasis: CardActionButton.Emphasis = compact ? .tinted : .neutral
        return HStack(spacing: spacing) {
            if comment.status != .reusable {
                cardActionButton(icon: "doc.on.doc", tooltip: L10n.tr("Copy"), tint: Color.remarcPrimary(for: colorScheme), size: buttonSize, emphasis: copyEmphasis) {
                    copyComment()
                }
                switch comment.status {
                case .open:
                    cardActionButton(
                        icon: "checkmark.circle",
                        tooltip: persistence.taskCompletionInFlight
                            ? L10n.tr("Updating tasks...")
                            : L10n.tr("Copy and Complete"),
                        tint: Color.remarcSuccess(for: colorScheme),
                        size: buttonSize,
                        emphasis: .softFill
                    ) {
                        copyAndCompleteComment()
                    }
                    .disabled(persistence.taskCompletionInFlight)
                    .opacity(persistence.taskCompletionInFlight ? 0.45 : 1)

                    cardActionButton(
                        icon: "play.fill",
                        tooltip: L10n.tr("Copy and Start"),
                        tint: Color.remarcButtonBase(for: colorScheme),
                        size: buttonSize,
                        emphasis: .solid
                    ) {
                        if ExportManager.shared.copyCommentAndStartDevelopment(comment) {
                            ToastManager.shared.show(L10n.tr("Copied; set to In Progress"))
                        } else {
                            ToastManager.shared.show(L10n.tr("Copy failed; status unchanged"))
                        }
                    }
                case .inProgress:
                    cardActionButton(
                        icon: "checkmark.circle",
                        tooltip: persistence.taskCompletionInFlight
                            ? L10n.tr("Updating tasks...")
                            : L10n.tr("Complete"),
                        tint: Color.remarcWarningButtonFill(for: colorScheme),
                        size: buttonSize,
                        emphasis: .solid
                    ) {
                        completeComment()
                    }
                    .disabled(persistence.taskCompletionInFlight)
                    .opacity(persistence.taskCompletionInFlight ? 0.45 : 1)
                case .deferred:
                    cardActionButton(icon: "arrow.uturn.backward", tooltip: L10n.tr("Move back to Open"), tint: Color.remarcPrimary(for: colorScheme), size: buttonSize, emphasis: deferredReturnEmphasis) {
                        persistence.setCommentStatus(comment.id, to: .open)
                        ToastManager.shared.show(L10n.tr("Moved to Open"))
                    }
                case .reusable, .resolved:
                    EmptyView()
                }
            }
            cardActionButton(icon: "folder", tooltip: L10n.tr("Move to\u{2026}"), tint: Color.remarcPrimary(for: colorScheme), size: buttonSize) {
                if isMoveDropdownOpen {
                    DropdownPanelController.shared.dismiss()
                } else {
                    isMoveDropdownOpen = true
                    SessionMoveDropdown.show(
                        for: comment,
                        anchor: moveAnchorRef,
                        colorScheme: colorScheme,
                        onDismiss: { isMoveDropdownOpen = false }
                    )
                }
            }
            .overlay(DropdownAnchor(ref: moveAnchorRef).allowsHitTesting(false))
            if !enabledWebhooks.isEmpty {
                cardActionButton(icon: "paperplane", tooltip: L10n.tr("Send to webhook"), tint: Color.remarcPrimary(for: colorScheme), size: buttonSize) {
                    if enabledWebhooks.count == 1 {
                        WebhookService.shared.sendManually(enabledWebhooks[0], comment: comment)
                    } else if isWebhookDropdownOpen {
                        DropdownPanelController.shared.dismiss()
                    } else {
                        showWebhookDropdown()
                    }
                }
                .overlay(DropdownAnchor(ref: webhookAnchorRef).allowsHitTesting(false))
            }
            cardActionButton(icon: "trash", tooltip: L10n.tr("Delete"), tint: Color.remarcError(for: colorScheme), size: buttonSize, emphasis: dangerEmphasis) {
                showDeleteConfirmation = true
            }
            .popover(isPresented: $showDeleteConfirmation, arrowEdge: .bottom) {
                deleteConfirmationPopover
            }
        }
    }

    private func showWebhookDropdown() {
        guard let screenFrame = webhookAnchorRef.screenFrame() else { return }
        isWebhookDropdownOpen = true
        let cs = colorScheme
        let hooks = enabledWebhooks
        let target = comment

        DropdownPanelController.shared.show(
            below: screenFrame,
            width: 180,
            colorScheme: cs,
            anchorWindowLevel: webhookAnchorRef.windowLevel(),
            onDismiss: { isWebhookDropdownOpen = false }
        ) {
            WebhookDropdownPanel(webhooks: hooks, colorScheme: cs) { hook in
                DropdownPanelController.shared.dismiss()
                WebhookService.shared.sendManually(hook, comment: target)
            }
        }
    }

    private func highlighted(_ text: String) -> AttributedString {
        SearchHighlight.attributed(text, terms: searchTerms, color: Color.remarcWarning(for: colorScheme).opacity(0.35))
    }

    private func cardActionButton(icon: String, tooltip: String, tint: Color, size: CGFloat = 22, emphasis: CardActionButton.Emphasis = .neutral, action: @escaping () -> Void) -> some View {
        CardActionButton(icon: icon, tooltip: tooltip, tint: tint, size: size, emphasis: emphasis, action: action)
    }

    // MARK: - Delete Confirmation

    private var deleteConfirmationPopover: some View {
        VStack(spacing: 8) {
            Text(L10n.tr("Delete this comment?"))
                .font(.system(size: 12, weight: .medium))
            HStack(spacing: 8) {
                ConfirmationButton(label: L10n.tr("Cancel"), role: .cancel) {
                    showDeleteConfirmation = false
                }
                ConfirmationButton(label: L10n.tr("Delete"), role: .destructive) {
                    showDeleteConfirmation = false
                    let commentID = comment.id
                    let originalSessionID = comment.sessionID
                    AppServices.shared.comments.deleteComment(commentID)
                    ToastManager.shared.show(L10n.tr("Deleted"), undo: {
                        // The card may come from another session in the "All" view,
                        // so restore it where it was rather than into the active one.
                        let persistence = AppServices.shared.comments
                        let sessionID = persistence.activeSessions.contains { $0.id == originalSessionID }
                            ? originalSessionID
                            : persistence.appState.activeSessionID
                        if let sessionID {
                            persistence.restoreComment(commentID, to: sessionID)
                        }
                    }, duration: 5.0)
                }
            }
        }
        .padding(12)
    }
}

// MARK: - Card Surface Modifier

struct CardSurfaceModifier: ViewModifier {
    let isHovered: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                    .fill(Color.remarcCommentCardSurface(for: colorScheme, hovered: isHovered))
                    .shadow(
                        color: .black.opacity(colorScheme == .dark
                            ? 0.25 : 0.05),
                        radius: 4,
                        y: 2
                    )
                    .shadow(
                        color: .black.opacity(colorScheme == .dark
                            ? 0.15 : 0.03),
                        radius: 1,
                        y: 1
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(isHovered ? 0.18 : 0.12)
                            : Color.black.opacity(isHovered ? 0.1 : 0.06),
                        lineWidth: 0.5
                    )
            )
    }
}

// MARK: - Truncating Quote Text

/// Displays quote text with a configurable line limit and tail truncation.
private struct TruncatingQuoteText: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let text: AttributedString
    let accentColor: Color
    var lineLimit: Int = 2

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .italic()
            .foregroundStyle(accentColor)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }
}

// MARK: - Search Highlight

enum SearchHighlight {
    /// Builds the text segment by segment, so no index conversion between
    /// `String` and `AttributedString` is needed.
    static func attributed(_ text: String, terms: [String], color: Color) -> AttributedString {
        let ranges = CommentListQuery.matchRanges(of: terms, in: text).sorted { $0.lowerBound < $1.lowerBound }
        guard !ranges.isEmpty else { return AttributedString(text) }
        var result = AttributedString()
        var cursor = text.startIndex
        for range in ranges where range.upperBound > cursor {
            let start = max(range.lowerBound, cursor)
            if cursor < start {
                result += AttributedString(String(text[cursor..<start]))
            }
            var hit = AttributedString(String(text[start..<range.upperBound]))
            hit.swiftUI.backgroundColor = color
            result += hit
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            result += AttributedString(String(text[cursor...]))
        }
        return result
    }
}

// MARK: - Snippet Copy Pill

private struct SnippetCopyPill: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let colorScheme: ColorScheme
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let snippetColor = Color.remarcSnippet(for: colorScheme)
        let fill = isHovered
            ? Color.remarcSnippetSoftFillHover(for: colorScheme)
            : Color.remarcSnippetSoftFill(for: colorScheme)

        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 9, weight: .semibold))
                Text(L10n.tr("Copy"))
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(snippetColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(fill)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L10n.tr("Copy"))
        .accessibilityLabel(L10n.tr("Copy"))
        .accessibilityIdentifier("remarc.card.snippet.copy")
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}

// MARK: - Card Action Button

struct CardActionButton: View {
    enum Emphasis: Equatable, Sendable {
        case neutral
        case tinted
        case softFill
        case solid
    }

    @ObservedObject private var localization = LocalizationManager.shared
    let icon: String
    let tooltip: String
    let tint: Color
    var size: CGFloat = 22
    var emphasis: Emphasis = .neutral
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var foregroundColor: Color {
        switch emphasis {
        case .neutral:
            return isHovered ? tint : .primary.opacity(0.45)
        case .tinted, .softFill:
            return tint
        case .solid:
            return .white
        }
    }

    private var backgroundColor: Color {
        switch emphasis {
        case .neutral:
            return .clear
        case .tinted:
            return isHovered ? tint.opacity(colorScheme == .dark ? 0.16 : 0.11) : .clear
        case .softFill:
            if isHovered {
                return tint.opacity(colorScheme == .dark ? 0.28 : 0.20)
            }
            return tint.opacity(colorScheme == .dark ? 0.18 : 0.12)
        case .solid:
            return tint
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(
                    size: emphasis == .solid ? 10.5 : 11,
                    weight: emphasis == .solid ? .semibold : .regular
                ))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(backgroundColor)
                        .overlay {
                            if emphasis == .solid && isHovered {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.12))
                            }
                        }
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(.easeInOut(duration: 0.12), value: isHovered)
    }
}

// MARK: - Web Context Badge

struct WebContextBadge: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let webContext: WebContext
    var regionElements: [WebContext]?
    let colorScheme: ColorScheme
    @State private var showPopover = false

    private var elementCount: Int? {
        guard let elements = regionElements, elements.count > 1 else { return nil }
        return elements.count
    }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(Color.remarcPrimary(for: colorScheme))
            if let count = elementCount {
                Text("\(count)")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.remarcPrimary(for: colorScheme))
            }
        }
        .frame(minWidth: 16, minHeight: 16)
        .padding(.horizontal, elementCount != nil ? 4 : 0)
        .background(Color.remarcPrimary(for: colorScheme).opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
        .onHover { hovering in
            showPopover = hovering
        }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            webContextPopoverContent
        }
    }

    private var webContextPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                Text(L10n.tr("Web Context"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }

            if let name = webContext.componentName {
                row(label: L10n.tr("Component"), value: name)
            }
            if let path = webContext.filePath {
                row(label: L10n.tr("Source"), value: path)
            }
            if let chain = webContext.reactComponents, !chain.isEmpty {
                row(label: L10n.tr("Via"), value: chain)
            }
            if let elementName = webContext.elementName {
                row(label: L10n.tr("Element"), value: elementName)
            }
            if let elementPath = webContext.elementPath {
                row(label: L10n.tr("Element Path"), value: elementPath)
            }
            if let selector = webContext.selector {
                row(label: L10n.tr("Selector"), value: selector)
            }
            if let selectedText = webContext.selectedText {
                row(label: L10n.tr("Selected Text"), value: selectedText)
            }
            if let cssClasses = webContext.cssClasses, !cssClasses.isEmpty {
                row(label: L10n.tr("Classes"), value: cssClasses)
            }

            if let url = webContext.pageUrl {
                row(label: L10n.tr("URL"), value: url)
            }

            if let styles = webContext.computedStyles, !styles.isEmpty {
                row(label: L10n.tr("Computed Styles"), value: styles)
            }

            if let a11y = webContext.accessibility, !a11y.isEmpty {
                row(label: L10n.tr("Accessibility"), value: a11y)
            }

            if let nearby = webContext.nearbyText, !nearby.isEmpty {
                row(label: L10n.tr("Nearby Text"), value: nearby)
            }

            if let bbox = webContext.boundingBox {
                let parts = [
                    bbox.x.map { "x: \($0)" },
                    bbox.y.map { "y: \($0)" },
                    bbox.width.map { "w: \($0)" },
                    bbox.height.map { "h: \($0)" },
                ].compactMap { $0 }
                if !parts.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("Bounding Box"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.45))
                            .textCase(.uppercase)
                        WrapLayout(horizontalSpacing: 4, verticalSpacing: 4) {
                            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                                TagChip(text: p)
                            }
                        }
                    }
                }
            }

            if let nearbyEls = webContext.nearbyElements, !nearbyEls.isEmpty {
                row(label: L10n.tr("Nearby Elements"), value: nearbyEls)
            }

            if let elements = regionElements, elements.count > 1 {
                Text(L10n.tr("Region Elements (\(elements.count))"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.45))
                    .textCase(.uppercase)
                ForEach(Array(elements.prefix(5).enumerated()), id: \.offset) { _, el in
                    Text(el.displaySummary ?? el.elementName ?? el.selector ?? "unknown")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(1)
                }
                if elements.count > 5 {
                    Text(L10n.tr("+\(elements.count - 5) more"))
                        .font(.system(size: 10))
                        .foregroundStyle(.primary.opacity(0.4))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 320)
    }

    private func row(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.45))
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
    }
}

/// Badge surfaced alongside `WebContextBadge` when a comment carries
/// HyperFrames composition context. Renders the official HyperFrames mark
/// (cyan-to-green wedges) and reveals the full structured prompt on hover
/// so the user can see what the agent will receive.
///
/// This is a debug-only / experimental visualization. It only appears when
/// `webContext.hyperframesContext` is non-empty, which itself depends on the
/// `webContextHyperframesEnabled` toggle in Preferences → Experimental.
struct HyperframesContextBadge: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let hyperframesContext: String
    let colorScheme: ColorScheme
    @State private var showPopover = false

    /// Bridge emits `Label: value` lines (same shape as Web Context). Parse so
    /// the popover renders rows identical to `WebContextBadge`.
    private var parsedRows: [(label: String, value: String)] {
        hyperframesContext.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let raw = String(line).trimmingCharacters(in: .whitespaces)
            guard let colon = raw.firstIndex(of: ":") else { return nil }
            let label = String(raw[raw.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if label.isEmpty || value.isEmpty { return nil }
            return (label, value)
        }
    }

    var body: some View {
        Image("HyperFramesLogo")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 12, height: 12)
            .padding(2)
            .background(
                Color.remarcAccent(for: colorScheme).opacity(0.12),
                in: RoundedRectangle(cornerRadius: 3)
            )
            .contentShape(Rectangle())
            // Hover-driven popover, matching WebContextBadge. With the
            // compact Label:value format the popover fits without scrolling,
            // so dismiss-on-mouseout is fine. Text selection is the only
            // affordance lost vs click-to-pin.
            .onHover { hovering in
                showPopover = hovering
            }
            .popover(isPresented: $showPopover, arrowEdge: .bottom) {
                hyperframesPopoverContent
            }
            .help(L10n.tr("HyperFrames composition context attached"))
            .accessibilityLabel(L10n.tr("HyperFrames context attached"))
    }

    private var hyperframesPopoverContent: some View {
        let rows = parsedRows
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image("HyperFramesLogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 14, height: 14)
                Text(L10n.tr("HyperFrames Context"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }

            if rows.isEmpty {
                // Fallback for unexpected non-Label:value content — show raw,
                // selectable, scrollable.
                ScrollView(.vertical) {
                    Text(hyperframesContext)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxHeight: 320)
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, entry in
                            row(label: entry.label, value: entry.value)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    /// Mirrors `WebContextBadge.row(label:value:)` for style parity. Multi-part
    /// values (separator " · ") render as outlined tag chips in a flow layout
    /// so wrapped lines never start with a stray separator. Single-string
    /// values render as plain text like the Web Context popover.
    @ViewBuilder
    private func row(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.45))
                .textCase(.uppercase)

            let parts = value.components(separatedBy: " · ")
            if parts.count > 1 {
                WrapLayout(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        tagChip(part)
                    }
                }
            } else {
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tagChip(_ text: String) -> some View {
        TagChip(text: text)
    }
}

/// Small outlined chip for discrete metadata values. Used in the WrapLayout
/// inside `HyperframesContextBadge` and `WebContextBadge` so multi-part
/// values render as a flow of selectable pills rather than a single
/// punctuation-separated line that can break awkwardly on wrap.
struct TagChip: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(.primary.opacity(0.88))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
            )
            .textSelection(.enabled)
    }
}

/// Simple flow / wrap layout — places subviews horizontally until they
/// exceed the proposed width, then breaks to a new line. Used for tag
/// chips in `HyperframesContextBadge` so multi-part values never end up
/// with a separator character at the start of a wrap line.
struct WrapLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(subviews: subviews, maxWidth: maxWidth)
        let totalHeight = rows.reduce(0) { acc, r in acc + r.height } + verticalSpacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: min(maxWidth, widest), height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(subviews: subviews, maxWidth: bounds.width)
        var y = bounds.minY
        for r in rows {
            var x = bounds.minX
            for idx in r.indices {
                let size = subviews[idx].sizeThatFits(.unspecified)
                subviews[idx].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + horizontalSpacing
            }
            y += r.height + verticalSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (i, sv) in subviews.enumerated() {
            let s = sv.sizeThatFits(.unspecified)
            let wouldExceed = current.width + (current.indices.isEmpty ? 0 : horizontalSpacing) + s.width > maxWidth
            if wouldExceed && !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            if !current.indices.isEmpty { current.width += horizontalSpacing }
            current.indices.append(i)
            current.width += s.width
            current.height = max(current.height, s.height)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Webhook Dropdown Panel

private struct WebhookDropdownPanel: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let webhooks: [Webhook]
    let colorScheme: ColorScheme
    let onSelect: (Webhook) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(webhooks) { hook in
                MoveSessionRow(
                    name: hook.name,
                    icon: "paperplane",
                    colorScheme: colorScheme,
                    onSelect: { onSelect(hook) }
                )
            }
        }
        .padding(5)
        .frame(width: 180)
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

// MARK: - Dropdown Row

private struct MoveSessionRow: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let name: String
    var icon: String? = nil
    let colorScheme: ColorScheme
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.remarcPrimary(for: colorScheme))
                        .frame(width: 14)
                }
                Text(name)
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
            isHovered = hovering
        }
    }
}
