import CoreLocalization
import CorePlatform
import CoreTheme
import CoreUI
import FeatureComments
import FeatureSettings
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PopoverContentView: View {
    @ObservedObject private var localization = LocalizationManager.shared
    var fillWidth: Bool = false
    /// Pushes the content down (used for the menu bar panel's arrow strip) while the
    /// background gradient keeps filling the full view, so the arrow matches the body color.
    var topInset: CGFloat = 0

    @ObservedObject private var toastManager = ToastManager.shared
    @ObservedObject private var persistence = AppServices.shared.comments
    @ObservedObject private var popoverController = MenuBarPopoverController.shared
    @ObservedObject private var detachedController = DetachedWindowController.shared
    @ObservedObject private var settings = SettingsManager.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchText = ""
    @State private var isSearching = false
    @AppStorage("commentListNewestFirst") private var sortNewestFirst = true
    @State private var focusedCommentID: UUID?
    @State private var showDeleteAllConfirmation = false
    @State private var showResolveAllConfirmation = false
    @State private var showClearPrompt = false
    @State private var clearPromptProgress: CGFloat = 0
    @State private var clearPromptCancelled = false
    @State private var showAutoClearCountdown = false
    @State private var autoClearProgress: CGFloat = 0
    @State private var autoClearCancelled = false
    @State private var pendingExportReceipt: ExportReceipt?
    @State private var exportClearGeneration = UUID()
    @State private var showingHistory = false
    @State private var restoredCommentID: UUID?
    @State private var historySearchText = ""
    @State private var isHistorySearching = false
    @State private var historySortNewestFirst = true
    @State private var historyTab: HistoryTab = .comments
    @AppStorage("commentListMode") private var listModeStorage = CommentListMode.tasks.rawValue
    @State private var observedCommentSnapshot: SessionCommentSnapshot?
    @State private var searchHiddenAt: Date?
    @State private var keyboardScrollTarget: UUID?
    @StateObject private var cardDragState = BoardCardDragState()
    @State private var isTasksTabDropTargeted = false
    @State private var completingColumn: BoardColumnKind?
    @FocusState private var isSearchFieldFocused: Bool

    /// Reopening the panel within this window resumes the previous search.
    private static let searchRetention: TimeInterval = 60
    /// Keep the content boundary stable when switching header modes.
    private static let headerHeight: CGFloat = 44

    private var listMode: CommentListMode {
        CommentListMode(rawValue: listModeStorage) ?? .tasks
    }

    private func setListMode(_ mode: CommentListMode) {
        listModeStorage = mode.rawValue
    }

    private enum HistoryTab: String {
        case comments, sessions
    }

    private struct SessionCommentSnapshot: Equatable {
        let sessionID: UUID?
        let commentIDs: Set<UUID>
    }

    private var currentCommentSnapshot: SessionCommentSnapshot {
        SessionCommentSnapshot(
            sessionID: persistence.appState.activeSessionID,
            commentIDs: Set(persistence.activeComments.map(\.id))
        )
    }

    // MARK: - Computed Comments

    /// What the board or search list shows, derived once per render.
    private struct ListModel {
        var columns: [BoardColumn] = []
        var searchResults: [Comment] = []
        var sessionCounts = CommentListQuery.SessionCounts()
        var scopeIsEmpty = true
    }

    private var searchTerms: [String] {
        isSearching ? CommentListQuery.searchTerms(from: searchText) : []
    }

    private var listModel: ListModel {
        let terms = searchTerms
        let scoped = persistence.activeComments
        let sessionName = persistence.activeSession?.name

        var model = ListModel()
        model.scopeIsEmpty = scoped.isEmpty
        if let activeID = persistence.appState.activeSessionID {
            model.sessionCounts = CommentListQuery.sessionCounts(of: scoped)[activeID] ?? CommentListQuery.SessionCounts()
        }
        model.columns = CommentListQuery.boardColumns(
            in: scoped,
            groups: persistence.activeCardGroups,
            mode: listMode,
            newestFirst: sortNewestFirst
        )
        if !terms.isEmpty {
            model.searchResults = CommentListQuery.visibleComments(
                in: scoped,
                mode: listMode,
                terms: terms,
                sessionName: sessionName,
                newestFirst: sortNewestFirst
            )
        }
        return model
    }

    private var hasComments: Bool {
        !persistence.activeComments.isEmpty
    }

    /// Match a column's IDs while preserving the existing chronological export order.
    private func chronologicalComments(for column: BoardColumn) -> [Comment] {
        chronologicalComments(matching: column.comments)
    }

    private func chronologicalComments(matching subset: [Comment]) -> [Comment] {
        let ids = Set(subset.map(\.id))
        return persistence.activeComments.filter { ids.contains($0.id) }
    }

    // MARK: - Body

    var body: some View {
        let model = listModel
        ZStack(alignment: .top) {
            // Gradient fills the full panel area supplied by the hosting view.
            // ignoresSafeArea lets it extend behind the titlebar in detached mode.
            Color.remarcBackgroundGradient(for: colorScheme)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                // Navigation fills the height chosen by the comment pane;
                // its session count must not increase the panel's ideal size.
                Color.clear
                    .frame(width: WorkspaceMetrics.sessionSidebarWidth)
                    .overlay {
                        SessionSidebarView {
                            if showingHistory { dismissHistory() }
                        }
                    }

                Rectangle()
                    .fill(Color.remarcHairline(for: colorScheme))
                    .frame(width: WorkspaceMetrics.paneDividerWidth)

                commentPane(model: model)
                    .frame(minWidth: WorkspaceMetrics.commentPaneWidth,
                           maxWidth: fillWidth ? .infinity : WorkspaceMetrics.commentPaneWidth)
                    .background(Color.remarcPanelBase(for: colorScheme))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("remarc.comments.pane")
            }
            .frame(minHeight: fillWidth ? WorkspaceMetrics.popoverMinHeight : nil)
            .padding(.top, topInset)
        }
        .frame(width: fillWidth ? nil : WorkspaceMetrics.popoverWidth)
        .frame(minWidth: fillWidth ? WorkspaceMetrics.popoverWidth : nil,
               maxWidth: fillWidth ? .infinity : nil)
        .overlay(alignment: .topTrailing) {
            if popoverController.isDetached {
                let isBarHeaderVisible = showingHistory || isSearching
                headerButton(icon: detachedController.isPinned ? "pin.fill" : "pin") {
                    detachedController.togglePin()
                }
                .help(detachedController.isPinned ? L10n.tr("Unpin window") : L10n.tr("Pin window"))
                .padding(.top, (isBarHeaderVisible ? 9 : 15) + topInset)
                .padding(.trailing, isBarHeaderVisible ? 10 : 16)
                .ignoresSafeArea()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let toast = toastManager.currentToast {
                ToastOverlay(toast: toast)
                    .frame(width: WorkspaceMetrics.commentPaneWidth)
                    .padding(.bottom, 52)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toastManager.currentToast?.id)
        // Material background, rounded corners, and shadow provided by
        // NSVisualEffectView + maskImage in MenuBarPopoverController
        .remarcArrowKeys(onDirection: { direction in
            moveFocus(direction: direction, in: model)
        })
        .onRemarcChange(of: popoverController.isVisible) { visible in
            if visible {
                if let hiddenAt = searchHiddenAt, Date().timeIntervalSince(hiddenAt) > Self.searchRetention {
                    searchText = ""
                    isSearching = false
                }
                searchHiddenAt = nil
            }
            if !visible {
                searchHiddenAt = Date()
                showingHistory = false
                historySearchText = ""
                isHistorySearching = false
                historyTab = .comments
                cardDragState.reset()
                isTasksTabDropTargeted = false
            }
        }
        .onAppear {
            observedCommentSnapshot = currentCommentSnapshot
        }
        .onRemarcChange(of: currentCommentSnapshot) { snapshot in
            defer { observedCommentSnapshot = snapshot }
            guard let previous = observedCommentSnapshot else { return }
            if CommentListQuery.shouldReturnToTasks(
                mode: listMode,
                previousSessionID: previous.sessionID,
                currentSessionID: snapshot.sessionID,
                previousCommentIDs: previous.commentIDs,
                currentComments: persistence.activeComments
            ) {
                setListMode(.tasks)
            }
        }
        .onRemarcChange(of: restoredCommentID) { restoredID in
            if CommentListQuery.shouldReturnToTasks(
                mode: listMode,
                previousSessionID: observedCommentSnapshot?.sessionID,
                currentSessionID: persistence.appState.activeSessionID,
                previousCommentIDs: observedCommentSnapshot?.commentIDs ?? [],
                currentComments: persistence.activeComments,
                restoredCommentID: restoredID
            ) {
                setListMode(.tasks)
            }
        }
        .onRemarcChange(of: persistence.appState.activeSessionID) { _ in
            focusedCommentID = nil
            keyboardScrollTarget = nil
            cardDragState.reset()
            isTasksTabDropTargeted = false
        }
        .onRemarcChange(of: listModeStorage) { _ in
            focusedCommentID = nil
            keyboardScrollTarget = nil
            cardDragState.reset()
            isTasksTabDropTargeted = false
        }
        .onRemarcChange(of: isSearching) { searching in
            if searching {
                cardDragState.reset()
                isTasksTabDropTargeted = false
            }
        }
        .onRemarcChange(of: showingHistory) { history in
            if history {
                cardDragState.reset()
                isTasksTabDropTargeted = false
            }
        }
        .onDisappear {
            cardDragState.reset()
            isTasksTabDropTargeted = false
        }
    }

    /// All comment/history controls keep the original pane width; session
    /// navigation takes its own additional space on the leading side.
    private func commentPane(model: ListModel) -> some View {
        VStack(spacing: 0) {
            if showingHistory {
                if isHistorySearching {
                    historySearchHeader
                } else {
                    historyHeader
                }
                Divider()
                if historyTab == .sessions {
                    SessionHistoryView(showingHistory: $showingHistory, searchText: $historySearchText, sortNewestFirst: $historySortNewestFirst)
                } else {
                    CommentHistoryView(showingHistory: $showingHistory, restoredCommentID: $restoredCommentID, searchText: $historySearchText, sortNewestFirst: $historySortNewestFirst)
                }
            } else {
                if isSearching {
                    searchHeader(model: model)
                    Divider()
                }
                CloudSyncBanner()

                if !searchTerms.isEmpty {
                    cardList(model)
                } else if model.scopeIsEmpty && listMode == .tasks && !isSearching {
                    emptyState
                } else {
                    boardBody(columns: model.columns)
                }

                if hasComments && !isSearching {
                    if showAutoClearCountdown {
                        Divider()
                        autoClearCountdown
                    } else if showClearPrompt {
                        Divider()
                        clearPrompt
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            Divider()
            footer(model: model)
        }
        .background(searchShortcut)
    }

    // MARK: - Board Column Header

    private func boardColumnHeader(_ column: BoardColumn, reservePinSpace: Bool) -> some View {
        let statusColor = CommentStatus.color(for: column.kind.targetStatus, colorScheme: colorScheme)
        return HStack(spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: column.kind.iconName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
                Text(column.kind.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)
                Text("\(column.comments.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(column.comments.isEmpty ? AnyShapeStyle(.primary.opacity(0.35)) : AnyShapeStyle(statusColor))
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 16)
                    .background(
                        Capsule().fill(column.comments.isEmpty
                            ? Color.remarcNeutralFill(for: colorScheme)
                            : statusColor.opacity(colorScheme == .dark ? 0.16 : 0.12))
                    )
                    .fixedSize()
            }
            .help(column.kind.help)

            Spacer(minLength: 4)

            columnHeaderActions(for: column)
        }
        .padding(.leading, 10)
        .padding(.trailing, reservePinSpace ? 40 : 10)
        .frame(height: 36)
    }

    @ViewBuilder
    private func columnHeaderActions(for column: BoardColumn) -> some View {
        let disabled = column.comments.isEmpty || persistence.taskCompletionInFlight
        switch column.kind {
        case .open:
            let count = column.comments.count
            let isCompletingOpen = persistence.taskCompletionInFlight && completingColumn == .open
            let startAccessibilityLabel = count > 0
                ? L10n.tr("Copy and Start (\(count) open)")
                : L10n.tr("Copy and Start")
            let completeAccessibilityLabel = isCompletingOpen
                ? L10n.tr("Updating tasks...")
                : (count > 0
                   ? L10n.tr("Copy and Complete (\(count) open)")
                   : L10n.tr("Copy and Complete"))
            HStack(spacing: 4) {
                columnActionButton(icon: "doc.on.doc", title: L10n.tr("Copy this column")) {
                    copyAll(comments: chronologicalComments(for: column))
                }
                .help(L10n.tr("Copy this column"))
                .disabled(disabled)
                .accessibilityIdentifier("remarc.column.open.copy")

                columnActionButton(
                    icon: "checkmark.circle",
                    title: completeAccessibilityLabel,
                    isWorking: isCompletingOpen,
                    tint: Color.remarcSuccess(for: colorScheme)
                ) {
                    copyAllAndComplete(comments: chronologicalComments(for: column))
                }
                .help(isCompletingOpen
                      ? L10n.tr("Updating tasks...")
                      : L10n.tr("Copy Open comments and mark them completed"))
                .disabled(disabled)
                .accessibilityIdentifier("remarc.column.open.complete")

                columnActionButton(
                    icon: "play.fill",
                    title: startAccessibilityLabel,
                    count: count > 0 ? count : nil,
                    prominent: true
                ) {
                    copyAllAndStartDevelopment(comments: chronologicalComments(for: column))
                }
                .help(L10n.tr("Copy Open comments and set them to In Progress"))
                .disabled(disabled)
                .accessibilityIdentifier("remarc.column.open.start")
            }

        case .inProgress:
            let count = column.comments.count
            let isCompletingInProgress = persistence.taskCompletionInFlight && completingColumn == .inProgress
            let completeAccessibilityLabel = isCompletingInProgress
                ? L10n.tr("Updating tasks...")
                : (count > 0
                   ? L10n.tr("Complete visible in-progress tasks (\(count))")
                   : L10n.tr("Complete in-progress tasks"))
            HStack(spacing: 4) {
                columnActionButton(icon: "doc.on.doc", title: L10n.tr("Copy this column")) {
                    copyAll(comments: chronologicalComments(for: column))
                }
                .help(L10n.tr("Copy this column"))
                .disabled(disabled)
                .accessibilityIdentifier("remarc.column.inProgress.copy")

                columnActionButton(
                    icon: "checkmark.circle",
                    title: completeAccessibilityLabel,
                    count: count > 0 ? count : nil,
                    isWorking: isCompletingInProgress,
                    prominent: true,
                    tint: Color.remarcWarningButtonFill(for: colorScheme)
                ) {
                    let ids = Set(column.comments.map(\.id))
                    completeTasks(scope: .inProgress, commentIDs: ids, column: .inProgress)
                }
                .help(isCompletingInProgress
                      ? L10n.tr("Updating tasks...")
                      : L10n.tr("Complete visible in-progress tasks (\(count))"))
                .disabled(disabled)
                .accessibilityIdentifier("remarc.column.inProgress.complete")
            }

        case .deferred, .snippets:
            EmptyView()
        }
    }

    @ViewBuilder
    private var creationButtons: some View {
        creationButton(icon: RemarcSymbols.quickNote) {
            FloatingEditorController.shared.showForQuickNote()
        }
        .help(L10n.tr("New quick note"))

        creationButton(icon: "camera.viewfinder") {
            MenuBarPopoverController.shared.dismiss()
            AppServices.shared.capture.startCapture(
                onRegionSelected: { captureRect, sourceBundleID in
                    CommentInputController.shared.showForScreenshot(captureRect: captureRect, sourceBundleID: sourceBundleID)
                },
                onCancel: {
                    debugLog("PopoverHeader: screenshot capture cancelled")
                }
            )
        }
        .help(L10n.tr("Screenshot comment"))

    }

    /// Keep ⌘F available in every header, including History and active searches.
    private var searchShortcut: some View {
        Button(action: startSearch) { EmptyView() }
            .keyboardShortcut("f", modifiers: .command)
            .buttonStyle(.plain)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
    }

    private func startSearch() {
        withAnimation(.easeInOut(duration: 0.15)) {
            if showingHistory {
                isHistorySearching = true
            } else {
                isSearching = true
            }
        }
        focusSearchField()
    }

    private func showHistory() {
        withAnimation(.easeInOut(duration: 0.15)) { showingHistory = true }
    }

    // MARK: - History Header

    private func dismissHistory() {
        historySearchText = ""
        isHistorySearching = false
        historyTab = .comments
        withAnimation(.easeInOut(duration: 0.15)) { showingHistory = false }
    }

    private var historyTabPicker: some View {
        HStack(spacing: 0) {
            historyTabButton(L10n.tr("Comments"), tab: .comments)
            historyTabButton(L10n.tr("Sessions"), tab: .sessions)
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
        )
    }

    private func historyTabButton(_ title: String, tab: HistoryTab) -> some View {
        let isSelected = historyTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { historyTab = tab }
            historySearchText = ""
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.remarcPrimary(for: colorScheme) : .primary.opacity(0.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Color.remarcPrimary(for: colorScheme).opacity(colorScheme == .dark ? 0.15 : 0.10) : .clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("remarc.history.\(tab.rawValue)")
    }

    private var historyHeader: some View {
        ZStack {
            historyTabPicker

            // Left: back button
            HStack {
                headerButton(icon: "chevron.left") {
                    dismissHistory()
                }
                .help(L10n.tr("Back to comments"))
                Spacer()
            }

            // Right: search + sort
            HStack {
                Spacer()
                headerButton(icon: "magnifyingglass", action: startSearch)
                    .help(L10n.tr("Search history") + " (⌘F)")
                    .accessibilityLabel(L10n.tr("Search history"))
                    .accessibilityIdentifier("remarc.history.search.open")

                if hasHistoryContent {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            historySortNewestFirst.toggle()
                        }
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 12, weight: .medium))
                            .rotationEffect(.degrees(historySortNewestFirst ? 0 : 180))
                            .foregroundStyle(.primary.opacity(0.6))
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(historySortNewestFirst ? L10n.tr("Sort oldest first") : L10n.tr("Sort newest first"))
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Self.headerHeight)
        .padding(.trailing, popoverController.isDetached ? 32 : 0)
    }

    private var hasHistoryContent: Bool {
        if historyTab == .sessions { return !persistence.deletedSessions.isEmpty }
        return !persistence.deletedComments.isEmpty
    }

    private var historySearchHeader: some View {
        HStack(spacing: 8) {
            headerButton(icon: "chevron.left") {
                dismissHistory()
            }
            .help(L10n.tr("Back to comments"))

            contentSearchControls(
                text: $historySearchText,
                prompt: historyTab == .comments ? L10n.tr("Search history comments") : L10n.tr("Search history sessions"),
                onClose: closeHistorySearch
            )
        }
        .padding(.horizontal, 14)
        .frame(height: Self.headerHeight)
        .padding(.trailing, popoverController.isDetached ? 32 : 0)
    }

    private func closeHistorySearch() {
        historySearchText = ""
        withAnimation(.easeInOut(duration: 0.15)) {
            isHistorySearching = false
        }
    }

    // MARK: - Search Header

    private func searchHeader(model: ListModel) -> some View {
        HStack(spacing: 8) {
            contentSearchControls(
                text: $searchText,
                prompt: L10n.tr("Search this session"),
                onClose: closeSearch,
                onSubmit: { openSelectedComment(in: model) }
            )
                .modifier(SearchFieldArrowKeys(onMove: { delta in
                    moveFocus(direction: delta > 0 ? .down : .up, in: model)
                }))
        }
        .padding(.horizontal, 14)
        .frame(height: Self.headerHeight)
        .padding(.trailing, popoverController.isDetached ? 32 : 0)
    }

    private func contentSearchControls(
        text: Binding<String>, prompt: String,
        onClose: @escaping () -> Void, onSubmit: @escaping () -> Void = {}
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.6))

            TextField(prompt, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFieldFocused)
                .onSubmit(onSubmit)
                .onExitCommand(perform: onClose)
                .accessibilityLabel(prompt)
                .accessibilityIdentifier("remarc.content.search")

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.6))
            }
            .buttonStyle(.plain)
            .help(L10n.tr("Close search (Esc)"))
            .accessibilityLabel(L10n.tr("Close search (Esc)"))
            .accessibilityIdentifier("remarc.content.search.close")
        }
        .onAppear(perform: focusSearchField)
    }

    private func focusSearchField() {
        // The field editor needs a key window in the non-activating panel.
        MenuBarPopoverController.shared.makeKey()
        DispatchQueue.main.async {
            isSearchFieldFocused = true
        }
    }

    private func closeSearch() {
        searchText = ""
        withAnimation(.easeInOut(duration: 0.15)) {
            isSearching = false
        }
    }

    /// Enter in the search field opens the keyboard-selected card, or the first hit.
    private func openSelectedComment(in model: ListModel) {
        let target = model.searchResults.first { $0.id == focusedCommentID } ?? model.searchResults.first
        if let target {
            FloatingEditorController.shared.showForEdit(comment: target)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            RemarcBrandMark(size: 56)

            Text(L10n.tr("Capture an idea. Hand it to AI."))
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Board Body

    private func boardBody(columns: [BoardColumn]) -> some View {
        HStack(spacing: WorkspaceMetrics.boardColumnSpacing) {
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                let reservePinSpace = popoverController.isDetached && !isSearching && index == columns.count - 1
                let trayActions = CardGroupTrayActions(
                    onCopyGroup: { comments in
                        copyAll(comments: chronologicalComments(matching: comments))
                    },
                    onCopyAndStart: { comments in
                        copyAllAndStartDevelopment(comments: chronologicalComments(matching: comments))
                    },
                    onCopyAndComplete: { comments in
                        copyAllAndComplete(comments: chronologicalComments(matching: comments))
                    },
                    onSetStatus: { comments, newStatus in
                        setGroupFragmentStatus(comments, to: newStatus, in: column.kind)
                    },
                    onRename: { groupID, newName in
                        persistence.renameCardGroup(groupID, to: newName)
                    },
                    onDissolve: { group in
                        dissolveCardGroup(group)
                    }
                )
                BoardColumnView(
                    column: column,
                    colorScheme: colorScheme,
                    focusedCommentID: focusedCommentID,
                    keyboardScrollTarget: keyboardScrollTarget,
                    cardDragState: cardDragState,
                    persistence: persistence,
                    trayActions: trayActions,
                    header: {
                        boardColumnHeader(column, reservePinSpace: reservePinSpace)
                    },
                    cardView: { comment, showsStatus, onBeforeOpenEditor in
                        boardDraggableCard(
                            for: comment,
                            showsStatus: showsStatus,
                            onBeforeOpenEditor: onBeforeOpenEditor
                        )
                    }
                )
            }
        }
        .padding(WorkspaceMetrics.boardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func boardDraggableCard(
        for comment: Comment,
        showsStatus: Bool = true,
        onBeforeOpenEditor: (() -> Void)? = nil
    ) -> some View {
        let isDragging = cardDragState.draggingCommentID == comment.id
        return commentCard(
            for: comment,
            layout: .stacked,
            showsStatus: showsStatus,
            onBeforeOpenEditor: onBeforeOpenEditor
        )
            .opacity(isDragging ? 0.35 : 1)
            .overlay {
                if isDragging {
                    RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                        .strokeBorder(
                            Color.remarcPrimary(for: colorScheme).opacity(0.6),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                        .allowsHitTesting(false)
                }
            }
            .onDrag {
                cardDragState.beginDrag(commentID: comment.id)
                return NSItemProvider(object: CommentListQuery.dragPayload(forCommentID: comment.id) as NSString)
            }
    }

    // MARK: - Search Card List

    private func cardList(_ model: ListModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.searchResults) { comment in
                        commentCard(for: comment, layout: .inline)
                            .id(comment.id)
                    }
                    if model.searchResults.isEmpty {
                        Text(L10n.tr("No matching comments"))
                            .font(.system(size: 12))
                            .foregroundStyle(.primary.opacity(0.45))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 8)
                // Attach inside the document so the bridge finds this exact
                // scroll view, including when the pointer is over a thumbnail.
                .background(MouseWheelScrolling(commentIDs: model.searchResults.map(\.id)))
            }
            .scrollIndicators(.never)
            .background(ScrollerHider())
            .onRemarcChange(of: keyboardScrollTarget) { target in
                guard let target else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(target)
                }
            }
        }
    }

    private func commentCard(
        for comment: Comment,
        layout: CardLayout = .inline,
        showsStatus: Bool = true,
        onBeforeOpenEditor: (() -> Void)? = nil
    ) -> some View {
        CommentCardView(
            comment: comment,
            isFocused: focusedCommentID == comment.id,
            searchTerms: searchTerms,
            layout: layout,
            showsStatus: showsStatus,
            onBeforeOpenEditor: onBeforeOpenEditor
        )
        .overlay(
            RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                .fill(Color.remarcPrimary(for: colorScheme).opacity(restoredCommentID == comment.id ? 0.12 : 0))
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.8), value: restoredCommentID)
        )
        .overlay(alignment: .topTrailing) {
            SyncConflictBadge(commentID: comment.id)
                .offset(x: 5, y: -5)
        }
    }

    // MARK: - Footer

    /// Session-wide actions are off while searching or viewing history.
    private var sessionActionsDisabled: Bool {
        !hasComments || isSearching || showingHistory || persistence.taskCompletionInFlight
    }

    private func footer(model: ListModel) -> some View {
        let modeSwitchDisabled = isSearching || showingHistory
        let tasksCount = model.sessionCounts.active
        let secondaryCount = model.sessionCounts.deferred + model.sessionCounts.snippets
        let tasksDropEnabled = listMode == .snippets && !modeSwitchDisabled
        let tasksDropHighlighted = tasksDropEnabled && isTasksTabDropTargeted
            && (cardDragState.draggingCommentID != nil || cardDragState.draggingGroup != nil)

        return HStack(spacing: 6) {
            HStack(spacing: 2) {
                boardModeButton(
                    title: L10n.tr("Tasks"),
                    count: tasksCount,
                    isSelected: listMode == .tasks,
                    selectedTint: Color.remarcPrimary(for: colorScheme),
                    isDisabled: modeSwitchDisabled,
                    isDropHighlighted: tasksDropHighlighted
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        setListMode(.tasks)
                    }
                }
                .modifier(CommentDropTargetModifier(
                    enabled: tasksDropEnabled,
                    isTargeted: $isTasksTabDropTargeted,
                    targetStatus: .open,
                    cardDragState: cardDragState,
                    persistence: persistence
                ))
                .accessibilityIdentifier("remarc.footer.mode.tasks")

                boardModeButton(
                    title: L10n.tr("On Hold · Snippets"),
                    count: secondaryCount,
                    isSelected: listMode == .snippets,
                    selectedTint: CommentStatus.color(for: .deferred, colorScheme: colorScheme),
                    isDisabled: modeSwitchDisabled
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        setListMode(.snippets)
                    }
                }
                .accessibilityIdentifier("remarc.footer.mode.snippets")
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.remarcFilterTray(for: colorScheme))
            )
            .opacity(modeSwitchDisabled ? 0.45 : 1)

            iconFooterButton(icon: "magnifyingglass", action: startSearch)
                .help(L10n.tr("Search this session") + " (⌘F)")
                .accessibilityLabel(L10n.tr("Search this session"))
                .accessibilityIdentifier("remarc.comments.search.open")

            creationButtons

            Spacer(minLength: 0)

            moreMenu

            CloudSyncToolbarButton()

            iconFooterButton(icon: "gearshape") {
                PreferencesWindowController.shared.show()
            }
            .help(L10n.tr("Settings"))
            .accessibilityLabel(L10n.tr("Settings"))
            .accessibilityIdentifier("remarc.footer.settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.clear)
    }

    /// Search, history, sorting and the active session's bulk actions, grouped
    /// so the header can hold the status filters.
    private var moreMenu: some View {
        Menu {
            Button(action: startSearch) {
                Label(L10n.tr("Search\u{2026}  \u{2318}F"), systemImage: "magnifyingglass")
            }
            Button(action: showHistory) {
                Label(L10n.tr("History"), systemImage: RemarcSymbols.history)
            }
            .accessibilityIdentifier("remarc.history.open")
            Toggle(L10n.tr("Newest First"), isOn: $sortNewestFirst)

            Divider()

            if listMode != .snippets {
                Button {
                    showResolveAllConfirmation = true
                } label: {
                    Label(L10n.tr("Resolve All"), systemImage: "checkmark.bubble")
                }
                .disabled(sessionActionsDisabled || batchCompletableCommentCount == 0)
            }

            Button {
                exportToFile()
            } label: {
                Label(L10n.tr("Export to File\u{2026}"), systemImage: "arrow.down.doc")
            }
            .disabled(sessionActionsDisabled)

            if listMode != .snippets {
                Button(role: .destructive) {
                    showDeleteAllConfirmation = true
                } label: {
                    Label(L10n.tr("Delete All"), systemImage: "trash")
                }
                .disabled(sessionActionsDisabled)
            }
        } label: {
            ToolbarMenuLabel(icon: "ellipsis", colorScheme: colorScheme)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.tr("More"))
        .accessibilityLabel(L10n.tr("More"))
        .accessibilityIdentifier("remarc.footer.more")
        .popover(isPresented: $showResolveAllConfirmation, arrowEdge: .top) {
            resolveAllConfirmation
        }
        .background(
            Color.clear
                .popover(isPresented: $showDeleteAllConfirmation, arrowEdge: .top) {
                    deleteAllConfirmation
                }
        )
    }

    // MARK: - Clear Prompt (shown after Copy All / Export)

    private var clearPrompt: some View {
        VStack(spacing: 6) {
            HStack {
                Text(L10n.tr("Clear exported comments?"))
                    .font(.system(size: 11))
                Spacer()
                ConfirmationButton(label: L10n.tr("Keep"), role: .cancel) {
                    dismissClearPrompt()
                }
                ConfirmationButton(label: L10n.tr("Clear"), role: .destructive) {
                    clearPromptCancelled = true
                    exportClearGeneration = UUID()
                    let receipt = pendingExportReceipt
                    pendingExportReceipt = nil
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showClearPrompt = false
                    }
                    if let receipt {
                        Task { @MainActor in
                            if case .failure = persistence.clearExportedComments(receipt) {
                                ToastManager.shared.show(L10n.tr("Couldn’t clear exported comments"))
                            }
                        }
                    }
                }
            }
            HStack {
                Button {
                    PreferencesWindowController.shared.show(tab: "Export")
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.tr("Adjust copy all behavior in settings"))
                        Image(systemName: "gearshape")
                    }
                    .font(.system(size: 10))
                    .contentShape(Rectangle())
                }
                .buttonStyle(TertiaryLinkButtonStyle())
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .background(alignment: .bottom) {
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.remarcPrimary(for: colorScheme).opacity(0.4))
                    .frame(width: geo.size.width * (1 - clearPromptProgress))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func startClearPromptDismiss(generation: UUID) {
        clearPromptCancelled = false
        clearPromptProgress = 0
        withAnimation(.linear(duration: 5)) {
            clearPromptProgress = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            guard !clearPromptCancelled, exportClearGeneration == generation else { return }
            pendingExportReceipt = nil
            withAnimation(.easeInOut(duration: 0.25)) {
                showClearPrompt = false
            }
        }
    }

    private func dismissClearPrompt() {
        clearPromptCancelled = true
        exportClearGeneration = UUID()
        pendingExportReceipt = nil
        withAnimation(.easeInOut(duration: 0.25)) {
            showClearPrompt = false
        }
    }

    // MARK: - Auto-Clear Countdown

    private var autoClearCountdown: some View {
        HStack {
            let count = pendingExportReceipt?.count ?? 0
            Text(L10n.tr("Clearing \(count) comment\(count == 1 ? "" : "s")..."))
                .font(.system(size: 11))
            Spacer()
            Button(L10n.tr("Undo")) {
                cancelAutoClear()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.remarcPrimary(for: colorScheme))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(alignment: .leading) {
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.remarcPrimary(for: colorScheme).opacity(0.15))
                    .frame(width: geo.size.width * autoClearProgress)
            }
        }
    }

    private func startAutoClear(receipt: ExportReceipt, generation: UUID) {
        autoClearCancelled = false
        autoClearProgress = 0
        withAnimation(.linear(duration: 3)) {
            autoClearProgress = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard !autoClearCancelled,
                  exportClearGeneration == generation,
                  pendingExportReceipt == receipt else { return }
            showAutoClearCountdown = false
            pendingExportReceipt = nil
            Task { @MainActor in
                switch persistence.clearExportedComments(receipt) {
                case .success(let clearedIDs):
                    ToastManager.shared.show(L10n.tr("Cleared \(clearedIDs.count) comment\(clearedIDs.count == 1 ? "" : "s")"))
                case .failure:
                    ToastManager.shared.show(L10n.tr("Couldn’t clear exported comments"))
                }
            }
        }
    }

    private func cancelAutoClear() {
        autoClearCancelled = true
        exportClearGeneration = UUID()
        pendingExportReceipt = nil
        withAnimation(.easeOut(duration: 0.2)) {
            autoClearProgress = 0
        }
        showAutoClearCountdown = false
    }

    // MARK: - Delete All Confirmation

    private var deleteAllConfirmation: some View {
        let sessionName = persistence.activeSession?.name ?? "Inbox"
        return VStack(spacing: 8) {
            Text(L10n.tr("Delete all comments in \(sessionName)?"))
                .font(.system(size: 12, weight: .medium))
            HStack(spacing: 8) {
                ConfirmationButton(label: L10n.tr("Cancel"), role: .cancel) {
                    showDeleteAllConfirmation = false
                }
                ConfirmationButton(label: L10n.tr("Delete All"), role: .destructive) {
                    if let sessionID = persistence.appState.activeSessionID {
                        let clearedIDs = persistence.clearAllComments(in: sessionID)
                        showDeleteAllConfirmation = false
                        ToastManager.shared.show(L10n.tr("All comments deleted"), undo: {
                            persistence.restoreComments(clearedIDs)
                        }, duration: 5.0)
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Resolve All Confirmation

    private var resolveAllConfirmation: some View {
        let sessionName = persistence.activeSession?.name ?? "Inbox"
        let unresolvedCount = batchCompletableCommentCount
        return VStack(spacing: 8) {
            Text(L10n.tr("Resolve all \(unresolvedCount) comments in \(sessionName)?"))
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ConfirmationButton(label: L10n.tr("Cancel"), role: .cancel) {
                    showResolveAllConfirmation = false
                }
                ConfirmationButton(label: L10n.tr("Resolve All"), role: .confirm) {
                    showResolveAllConfirmation = false
                    completeTasks(scope: .allUnresolved)
                }
            }
        }
        .frame(maxWidth: 200)
        .padding(12)
    }

    private func dissolveCardGroup(_ group: CardGroup) {
        guard let dissolved = persistence.dissolveCardGroup(group.id) else { return }
        ToastManager.shared.show(
            L10n.tr("Ungrouped \"\(dissolved.group.name)\""),
            undo: {
                persistence.restoreCardGroup(dissolved.group, memberIDs: dissolved.memberIDs)
            },
            duration: 5
        )
    }

    private func setGroupFragmentStatus(
        _ comments: [Comment],
        to status: CommentStatus,
        in columnKind: BoardColumnKind
    ) {
        let ids = comments.map(\.id)
        guard !ids.isEmpty else { return }
        if status == .resolved {
            let scope: CommentCompletionScope = columnKind == .snippets ? .explicit : .allUnresolved
            completeTasks(scope: scope, commentIDs: Set(ids), column: columnKind)
            return
        }
        let previous = persistence.setCommentStatuses(ids, to: status)
        guard !previous.isEmpty else { return }
        ToastManager.shared.show(
            L10n.tr("Set \(previous.count) cards to \(status.label)"),
            undo: {
                persistence.restoreCommentStatuses(previous)
            },
            duration: 5
        )
    }

    private func completeTasks(scope: CommentCompletionScope, commentIDs: Set<UUID>? = nil, column: BoardColumnKind? = nil) {
        guard !persistence.taskCompletionInFlight,
              let sessionID = persistence.appState.activeSessionID else { return }
        completingColumn = column
        Task { @MainActor in
            defer { completingColumn = nil }
            await performCompletion(in: sessionID, scope: scope, commentIDs: commentIDs)
        }
    }

    private func performCompletion(in sessionID: UUID, scope: CommentCompletionScope, commentIDs: Set<UUID>?) async {
        switch await persistence.completeComments(in: sessionID, scope: scope, commentIDs: commentIDs) {
        case .failure(let error):
            ToastManager.shared.show(error.userMessage)
        case .success(let receipt):
            guard receipt.count > 0 else {
                ToastManager.shared.show(L10n.tr("No in-progress comments"))
                return
            }
            resetPostExportAction()
            ToastManager.shared.show(
                L10n.tr("Completed \(receipt.count) task\(receipt.count == 1 ? "" : "s")"),
                undo: {
                    Task { @MainActor in
                        switch await persistence.undoCompletion(receipt) {
                        case .failure(let error): ToastManager.shared.show(error.userMessage)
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

    private var batchCompletableCommentCount: Int {
        guard let sessionID = persistence.appState.activeSessionID else { return 0 }
        return persistence.comments(for: sessionID).filter { CommentCompletionScope.allUnresolved.includes($0.status) }.count
    }

    // MARK: - Actions

    private func copyAll(comments: [Comment]) {
        guard let session = persistence.activeSession else { return }
        guard !comments.isEmpty else { return }
        guard let receipt = ExportManager.shared.copySessionToClipboard(
            session,
            comments: comments,
            format: .markdown
        ) else {
            ToastManager.shared.show(L10n.tr("Couldn’t copy comments"))
            return
        }
        ToastManager.shared.show(L10n.tr("Copied \(receipt.count) comment\(receipt.count == 1 ? "" : "s")"))
        presentPostExportAction(for: receipt)
    }

    private func copyAllAndStartDevelopment(comments: [Comment]) {
        let hasPendingComments = comments.contains { $0.status == .open }
        guard let session = persistence.activeSession,
              let receipt = ExportManager.shared.copySessionAndStartDevelopment(
                session, comments: comments
              ) else {
            ToastManager.shared.show(L10n.tr("Copy failed; status unchanged"))
            return
        }
        // A development handoff keeps comments for tracking, including when an
        // earlier ordinary Copy All has a delayed clear action still pending.
        resetPostExportAction()
        ToastManager.shared.show(hasPendingComments
            ? L10n.tr("Copied \(receipt.count) comment\(receipt.count == 1 ? "" : "s"); pending comments set to In Progress")
            : L10n.tr("Copied \(receipt.count) comment\(receipt.count == 1 ? "" : "s")"))
    }

    private func copyAllAndComplete(comments: [Comment]) {
        guard !persistence.taskCompletionInFlight,
              let session = persistence.activeSession else { return }
        completingColumn = .open
        Task { @MainActor in
            defer { completingColumn = nil }
            switch await ExportManager.shared.copySessionAndComplete(session, comments: comments) {
            case .nothingToCopy:
                ToastManager.shared.show(L10n.tr("No open comments"))
            case .copyFailed:
                ToastManager.shared.show(L10n.tr("Copy failed; status unchanged"))
            case .completionFailed(_, let error):
                resetPostExportAction()
                ToastManager.shared.show(error.userMessage)
            case .completed(let copiedCount, let receipt):
                resetPostExportAction()
                guard receipt.count > 0 else {
                    ToastManager.shared.show(L10n.tr("Copied \(copiedCount) comment\(copiedCount == 1 ? "" : "s")"))
                    return
                }
                ToastManager.shared.show(
                    L10n.tr("Copied \(receipt.count) comment\(receipt.count == 1 ? "" : "s"); marked completed"),
                    undo: {
                        Task { @MainActor in
                            switch await persistence.undoCompletion(receipt) {
                            case .failure(let error): ToastManager.shared.show(error.userMessage)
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

    private func resetPostExportAction() {
        clearPromptCancelled = true
        autoClearCancelled = true
        exportClearGeneration = UUID()
        pendingExportReceipt = nil
        showClearPrompt = false
        showAutoClearCountdown = false
    }

    private func presentPostExportAction(for receipt: ExportReceipt) {
        // Invalidate delayed work from any prior receipt before presenting the
        // next action. Each delayed closure also captures this generation.
        resetPostExportAction()
        let generation = exportClearGeneration
        guard !receipt.clearableCommentIDs(in: persistence.activeComments).isEmpty else { return }
        pendingExportReceipt = receipt

        switch settings.clearAfterExportBehavior {
        case .delete:
            showAutoClearCountdown = true
            DispatchQueue.main.async {
                startAutoClear(receipt: receipt, generation: generation)
            }
        case .keep:
            pendingExportReceipt = nil
        case .ask:
            withAnimation(.easeInOut(duration: 0.25)) {
                showClearPrompt = true
            }
            DispatchQueue.main.async {
                startClearPromptDismiss(generation: generation)
            }
        }
    }

    private func exportToFile() {
        guard let session = persistence.activeSession else { return }
        let allComments = persistence.activeComments
        ExportManager.shared.saveSessionToFile(
            session,
            comments: allComments,
            format: SettingsManager.shared.outputFormat
        ) { receipt in
            guard let receipt else { return }
            ToastManager.shared.show(L10n.tr("Exported \(receipt.count) comment\(receipt.count == 1 ? "" : "s")"))
            presentPostExportAction(for: receipt)
        }
    }

    // MARK: - Keyboard Navigation

    private func moveFocus(direction: ArrowKeyDirection, in model: ListModel) {
        if !searchTerms.isEmpty {
            let delta: Int
            switch direction {
            case .down: delta = 1
            case .up: delta = -1
            case .left, .right: return
            }
            let list = model.searchResults
            guard !list.isEmpty else { return }
            if let current = focusedCommentID,
               let idx = list.firstIndex(where: { $0.id == current }) {
                let newIdx = max(0, min(list.count - 1, idx + delta))
                focusedCommentID = list[newIdx].id
            } else {
                focusedCommentID = delta > 0 ? list.first?.id : list.last?.id
            }
            keyboardScrollTarget = focusedCommentID
            return
        }

        let queryDirection: CommentListQuery.FocusDirection
        switch direction {
        case .up: queryDirection = .up
        case .down: queryDirection = .down
        case .left: queryDirection = .left
        case .right: queryDirection = .right
        }
        if let next = CommentListQuery.nextFocusedCommentID(
            current: focusedCommentID,
            direction: queryDirection,
            columns: model.columns
        ) {
            focusedCommentID = next
            keyboardScrollTarget = next
        }
    }

    // MARK: - Helpers

    private func headerButton(icon: String, action: @escaping () -> Void) -> some View {
        HoverTintButton(
            icon: icon, iconSize: 13, frameSize: 26,
            defaultColor: .primary.opacity(0.6),
            hoverColor: Color.remarcPrimary(for: colorScheme),
            action: action
        )
    }

    private func creationButton(icon: String, action: @escaping () -> Void) -> some View {
        CreationHeaderButton(
            icon: icon,
            brandColor: Color.remarcPrimary(for: colorScheme),
            colorScheme: colorScheme,
            action: action
        )
    }

    private func columnActionButton(icon: String, title: String, count: Int? = nil,
                                    isWorking: Bool = false, prominent: Bool = false,
                                    tint: Color? = nil,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if isWorking {
                    ProgressView().controlSize(.small)
                } else if let count, count > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: icon)
                            .font(.system(size: 10, weight: .semibold))
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                } else {
                    Label(title, systemImage: icon)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 11, weight: .medium))
                }
            }
        }
        .buttonStyle(RemarcToolbarButtonStyle(
            prominent: prominent,
            isWorking: isWorking,
            tint: tint,
            minWidth: 26,
            height: 24
        ))
        .accessibilityLabel(title)
    }

    private func boardModeButton(
        title: String,
        count: Int,
        isSelected: Bool,
        selectedTint: Color,
        isDisabled: Bool,
        isDropHighlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        BoardModeSwitchButton(
            title: title,
            count: count,
            isSelected: isSelected,
            selectedTint: selectedTint,
            colorScheme: colorScheme,
            isDropHighlighted: isDropHighlighted,
            action: action
        )
        .disabled(isDisabled)
    }

    private func iconFooterButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
        }
        .buttonStyle(RemarcToolbarButtonStyle())
    }
}

// MARK: - Board Column Frame Preferences & Drop State

private struct BoardTrayFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct BoardCardFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private enum BoardDropTarget: Equatable, Sendable {
    case none
    case blankChangeStatus
    case blankUngroup
    case tray(UUID)
    case cardCreateGroup(UUID)
}

@MainActor
private final class BoardColumnDropController: ObservableObject {
    @Published var activeTarget: BoardDropTarget = .none
    @Published private(set) var isPendingCardHover = false
    private var hoveringCardID: UUID?
    private var cardHoverTask: Task<Void, Never>?

    func updateHover(
        at location: CGPoint,
        column: BoardColumn,
        expandedGroupID: UUID?,
        expandedOverlayFrame: CGRect,
        trayFrames: [UUID: CGRect],
        cardFrames: [UUID: CGRect],
        dragState: BoardCardDragState,
        persistence: CommentStore
    ) {
        if let (_, sourceStatus) = dragState.draggingGroup {
            cancelCardHover()
            activeTarget = sourceStatus != column.kind.targetStatus ? .blankChangeStatus : .none
            return
        }

        guard let draggingID = dragState.draggingCommentID,
              let dragged = persistence.activeComments.first(where: { $0.id == draggingID }) else {
            reset()
            return
        }

        let draggedGroupID = persistence.activeCardGroup(for: dragged)?.id
        let isSameColumn = dragged.status == column.kind.targetStatus
        let fallbackBlank: BoardDropTarget = {
            if !isSameColumn { return .blankChangeStatus }
            if draggedGroupID != nil { return .blankUngroup }
            return .none
        }()

        // Hit-test the expanded floating tray overlay first since it sits above underlying items.
        if let expandedID = expandedGroupID,
           expandedOverlayFrame != .zero,
           expandedOverlayFrame.contains(location) {
            cancelCardHover()
            activeTarget = (draggedGroupID == expandedID && isSameColumn) ? .none : .tray(expandedID)
            return
        }

        // Hit-test collapsed trays.
        for item in column.items {
            if case .group(let group, _) = item,
               let frame = trayFrames[group.id],
               frame.contains(location) {
                cancelCardHover()
                activeTarget = (draggedGroupID == group.id && isSameColumn) ? .none : .tray(group.id)
                return
            }
        }

        // Hit-test loose ungrouped cards (requires 0.4s hover to arm group creation).
        for item in column.items {
            if case .card(let card) = item,
               card.id != dragged.id,
               let frame = cardFrames[card.id],
               frame.contains(location) {
                if hoveringCardID == card.id {
                    if activeTarget != .cardCreateGroup(card.id) {
                        activeTarget = fallbackBlank
                    }
                } else {
                    hoveringCardID = card.id
                    isPendingCardHover = true
                    activeTarget = fallbackBlank
                    cardHoverTask?.cancel()
                    let targetCardID = card.id
                    cardHoverTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(400))
                        guard let self, !Task.isCancelled, self.hoveringCardID == targetCardID else { return }
                        self.isPendingCardHover = false
                        withAnimation(.easeInOut(duration: 0.12)) {
                            self.activeTarget = .cardCreateGroup(targetCardID)
                        }
                    }
                }
                return
            }
        }

        // Column blank area.
        cancelCardHover()
        activeTarget = fallbackBlank
    }

    func cancelCardHover() {
        cardHoverTask?.cancel()
        cardHoverTask = nil
        hoveringCardID = nil
        isPendingCardHover = false
    }

    func reset() {
        cancelCardHover()
        activeTarget = .none
    }
}

@MainActor
private struct BoardColumnDropDelegate: DropDelegate {
    let column: BoardColumn
    let expandedGroupID: UUID?
    let expandedOverlayFrame: CGRect
    let trayFrames: [UUID: CGRect]
    let cardFrames: [UUID: CGRect]
    let cardDragState: BoardCardDragState
    let persistence: CommentStore
    let controller: BoardColumnDropController

    func validateDrop(info: DropInfo) -> Bool {
        cardDragState.draggingCommentID != nil || cardDragState.draggingGroup != nil
    }

    func dropEntered(info: DropInfo) {
        controller.updateHover(
            at: info.location,
            column: column,
            expandedGroupID: expandedGroupID,
            expandedOverlayFrame: expandedOverlayFrame,
            trayFrames: trayFrames,
            cardFrames: cardFrames,
            dragState: cardDragState,
            persistence: persistence
        )
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        controller.updateHover(
            at: info.location,
            column: column,
            expandedGroupID: expandedGroupID,
            expandedOverlayFrame: expandedOverlayFrame,
            trayFrames: trayFrames,
            cardFrames: cardFrames,
            dragState: cardDragState,
            persistence: persistence
        )
        let acceptable = controller.activeTarget != .none || controller.isPendingCardHover
        return DropProposal(operation: acceptable ? .move : .cancel)
    }

    func dropExited(info: DropInfo) {
        controller.reset()
    }

    func performDrop(info: DropInfo) -> Bool {
        let resolvedTarget = controller.activeTarget
        controller.reset()

        guard resolvedTarget != .none else {
            cardDragState.reset()
            return false
        }
        guard let provider = info.itemProviders(for: [.plainText]).first else {
            cardDragState.reset()
            return false
        }

        cardDragState.beginCommit()
        let dragState = cardDragState
        let store = persistence
        let destinationStatus = column.kind.targetStatus

        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            let payload = object as? String
            let commentID = payload.flatMap(CommentListQuery.commentID(fromDragPayload:))
            let groupDrag = payload.flatMap(CommentListQuery.groupDrag(fromPayload:))
            Task { @MainActor in
                if let (groupID, sourceStatus) = groupDrag {
                    if resolvedTarget == .blankChangeStatus {
                        dragState.finishGroupDrop(
                            groupID: groupID,
                            from: sourceStatus,
                            to: destinationStatus,
                            persistence: store
                        )
                    } else {
                        dragState.reset()
                    }
                    return
                }

                defer { dragState.reset() }
                guard let commentID,
                      let dragged = store.activeComments.first(where: { $0.id == commentID }) else {
                    return
                }

                switch resolvedTarget {
                case .none:
                    break

                case .blankChangeStatus:
                    if dragged.status != destinationStatus {
                        store.setCommentStatus(commentID, to: destinationStatus)
                    }

                case .blankUngroup:
                    if store.activeCardGroup(for: dragged) != nil {
                        store.removeCommentsFromGroup([commentID])
                        ToastManager.shared.show(L10n.tr("Removed from group"))
                    }

                case .tray(let targetGroupID):
                    guard let targetGroup = store.cardGroup(id: targetGroupID) else { return }
                    if dragged.status != destinationStatus {
                        store.setCommentStatus(commentID, to: destinationStatus)
                    }
                    if dragged.groupID != targetGroupID {
                        store.addComments([commentID], toGroup: targetGroupID)
                        CardGroupPreferences.lastUsedGroupID = targetGroupID
                        ToastManager.shared.show(L10n.tr("Added to \"\(targetGroup.name)\""))
                    }

                case .cardCreateGroup(let targetCardID):
                    guard targetCardID != commentID,
                          store.activeComments.contains(where: { $0.id == targetCardID }) else {
                        return
                    }
                    if dragged.status != destinationStatus {
                        store.setCommentStatus(commentID, to: destinationStatus)
                    }
                    if let created = store.createCardGroup(
                        named: L10n.tr("New Group"),
                        with: [targetCardID, commentID],
                        in: dragged.sessionID
                    ) {
                        CardGroupPreferences.lastUsedGroupID = created.id
                        dragState.pendingRenameGroupID = created.id
                        ToastManager.shared.show(L10n.tr("Created group \"\(created.name)\""))
                    }
                }
            }
        }
        return true
    }
}

// MARK: - Board Column View

private struct BoardColumnView<HeaderContent: View, CardContent: View>: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let column: BoardColumn
    let colorScheme: ColorScheme
    let focusedCommentID: UUID?
    let keyboardScrollTarget: UUID?
    @ObservedObject var cardDragState: BoardCardDragState
    @ObservedObject var persistence: CommentStore
    let trayActions: CardGroupTrayActions
    @ViewBuilder let header: () -> HeaderContent
    @ViewBuilder let cardView: (Comment, Bool, (() -> Void)?) -> CardContent

    @StateObject private var dropController = BoardColumnDropController()
    @State private var isHeaderDropTargeted = false
    @State private var expandedGroupID: UUID?
    @State private var hoveredTrayID: UUID?
    @State private var isOverlayHovered = false
    @State private var isOverlayMenuOpen = false
    @State private var renamingGroupID: UUID?
    @State private var expandTask: Task<Void, Never>?
    @State private var collapseTask: Task<Void, Never>?
    @State private var trayFrames: [UUID: CGRect] = [:]
    @State private var cardFrames: [UUID: CGRect] = [:]
    @State private var expandedOverlayFrame: CGRect = .zero
    @State private var columnBodyHeight: CGFloat = 0
    @State private var measuredOverlayHeight: CGFloat = 0

    private var coordinateSpaceName: String {
        "boardColumnBody-\(column.kind)"
    }

    private var statusColor: Color {
        CommentStatus.color(for: column.kind.targetStatus, colorScheme: colorScheme)
    }

    private var canHeaderAcceptDrop: Bool {
        if let (_, sourceStatus) = cardDragState.draggingGroup {
            return sourceStatus != column.kind.targetStatus
        }
        guard let draggingID = cardDragState.draggingCommentID,
              let dragged = persistence.activeComments.first(where: { $0.id == draggingID }) else {
            return false
        }
        return dragged.status != column.kind.targetStatus
    }

    private var columnDropBannerText: String? {
        if isHeaderDropTargeted && canHeaderAcceptDrop {
            return L10n.tr("Drop to set as \(column.kind.title)")
        }
        switch dropController.activeTarget {
        case .blankChangeStatus:
            return L10n.tr("Drop to set as \(column.kind.title)")
        case .blankUngroup:
            return L10n.tr("Drop to remove from group")
        case .none, .tray, .cardCreateGroup:
            return nil
        }
    }

    private var showColumnBorderHighlight: Bool {
        columnDropBannerText != nil
    }

    private var focusedGroupID: UUID? {
        guard let focusedCommentID else { return nil }
        for item in column.items {
            if case .group(let group, let members) = item,
               members.contains(where: { $0.id == focusedCommentID }) {
                return group.id
            }
        }
        return nil
    }

    private var activeExpandedGroup: (group: CardGroup, members: [Comment])? {
        guard let targetID = expandedGroupID ?? focusedGroupID else { return nil }
        for item in column.items {
            if case .group(let group, let members) = item, group.id == targetID {
                return (group, members)
            }
        }
        return nil
    }

    private var shouldKeepOverlayOpen: Bool {
        isOverlayHovered
            || (expandedGroupID != nil && hoveredTrayID == expandedGroupID)
            || isOverlayMenuOpen
            || (expandedGroupID != nil && renamingGroupID == expandedGroupID)
            || cardDragState.draggingCommentID != nil
            || (focusedGroupID != nil && focusedGroupID == expandedGroupID)
    }

    private func scrollItemID(for commentID: UUID) -> String? {
        for item in column.items {
            switch item {
            case .card(let comment) where comment.id == commentID:
                return item.id
            case .group(_, let members) where members.contains(where: { $0.id == commentID }):
                return item.id
            default:
                continue
            }
        }
        return nil
    }

    private func handleTrayHover(groupID: UUID, hovering: Bool) {
        if hovering {
            hoveredTrayID = groupID
            collapseTask?.cancel()
            collapseTask = nil
            if expandedGroupID == groupID { return }
            expandTask?.cancel()
            expandTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, hoveredTrayID == groupID else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    expandedGroupID = groupID
                }
            }
        } else {
            if hoveredTrayID == groupID {
                hoveredTrayID = nil
            }
            expandTask?.cancel()
            expandTask = nil
            scheduleCollapseIfNeeded()
        }
    }

    private func handleOverlayHover(_ hovering: Bool) {
        isOverlayHovered = hovering
        if hovering {
            collapseTask?.cancel()
            collapseTask = nil
        } else {
            scheduleCollapseIfNeeded()
        }
    }

    private func scheduleCollapseIfNeeded() {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if !shouldKeepOverlayOpen {
                withAnimation(.easeIn(duration: 0.12)) {
                    expandedGroupID = nil
                    expandedOverlayFrame = .zero
                }
            }
        }
    }

    private func collapseOverlayImmediately() {
        expandTask?.cancel()
        expandTask = nil
        collapseTask?.cancel()
        collapseTask = nil
        isOverlayHovered = false
        expandedGroupID = nil
        expandedOverlayFrame = .zero
    }

    private func overlayTopOffset(for groupID: UUID) -> CGFloat {
        let padding: CGFloat = 8
        let trayMinY = trayFrames[groupID]?.minY ?? padding
        let maxAvailable = max(120, columnBodyHeight - padding * 2)
        let effectiveHeight = min(measuredOverlayHeight > 0 ? measuredOverlayHeight : 140, maxAvailable)
        let clampedTop = min(trayMinY, max(padding, columnBodyHeight - padding - effectiveHeight))
        return max(padding, clampedTop)
    }

    private func checkPendingRename() {
        guard let targetID = cardDragState.pendingRenameGroupID else { return }
        let hasGroup = column.items.contains {
            if case .group(let group, _) = $0 { return group.id == targetID }
            return false
        }
        if hasGroup {
            renamingGroupID = targetID
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header()
                .modifier(CommentDropTargetModifier(
                    enabled: true,
                    isTargeted: $isHeaderDropTargeted,
                    targetStatus: column.kind.targetStatus,
                    cardDragState: cardDragState,
                    persistence: persistence
                ))

            Rectangle()
                .fill(Color.remarcHairline(for: colorScheme))
                .frame(height: 1)

            if let bannerText = columnDropBannerText {
                Text(bannerText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(statusColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(statusColor.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                statusColor.opacity(0.75),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                    )
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            ZStack(alignment: .topLeading) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(column.items) { item in
                                switch item {
                                case .card(let comment):
                                    let isCreateGroupTarget = dropController.activeTarget == .cardCreateGroup(comment.id)
                                    VStack(spacing: 6) {
                                        cardView(comment, true, nil)
                                            .overlay {
                                                if isCreateGroupTarget {
                                                    RoundedRectangle(cornerRadius: WorkspaceMetrics.cardCornerRadius, style: .continuous)
                                                        .strokeBorder(statusColor, lineWidth: 1.5)
                                                        .allowsHitTesting(false)
                                                }
                                            }
                                        if isCreateGroupTarget {
                                            CardGroupDropPromptBar(
                                                text: L10n.tr("Drop to create a group"),
                                                tint: statusColor,
                                                colorScheme: colorScheme
                                            )
                                        }
                                    }
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: BoardCardFramesKey.self,
                                                value: [comment.id: geo.frame(in: .named(coordinateSpaceName))]
                                            )
                                        }
                                    )
                                    .id(item.id)

                                case .group(let group, let members):
                                    let isTrayDropTarget = dropController.activeTarget == .tray(group.id)
                                    let isDraggingThisTray = cardDragState.draggingGroup?.0 == group.id
                                        && cardDragState.draggingGroup?.1 == column.kind.targetStatus
                                    CardGroupTrayView(
                                        group: group,
                                        comments: members,
                                        status: column.kind.targetStatus,
                                        colorScheme: colorScheme,
                                        isRenaming: renamingGroupID == group.id && expandedGroupID != group.id,
                                        isDropHighlighted: isTrayDropTarget,
                                        dropPrompt: isTrayDropTarget ? L10n.tr("Drop to add to \"\(group.name)\"") : nil,
                                        isHeaderDragging: isDraggingThisTray,
                                        actions: trayActions,
                                        onStartRename: { renamingGroupID = group.id },
                                        onEndRename: {
                                            if renamingGroupID == group.id { renamingGroupID = nil }
                                            if cardDragState.pendingRenameGroupID == group.id {
                                                cardDragState.pendingRenameGroupID = nil
                                            }
                                        },
                                        onHoverTray: { hovering in
                                            handleTrayHover(groupID: group.id, hovering: hovering)
                                        },
                                        onStatusMenuOpenChanged: { open in
                                            isOverlayMenuOpen = open
                                            if !open { scheduleCollapseIfNeeded() }
                                        },
                                        onDragHeader: {
                                            cardDragState.beginGroupDrag(
                                                groupID: group.id,
                                                status: column.kind.targetStatus
                                            )
                                            return NSItemProvider(
                                                object: CommentListQuery.groupDragPayload(
                                                    groupID: group.id,
                                                    status: column.kind.targetStatus
                                                ) as NSString
                                            )
                                        },
                                        cardView: { comment in
                                            cardView(comment, false, nil)
                                        }
                                    )
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: BoardTrayFramesKey.self,
                                                value: [group.id: geo.frame(in: .named(coordinateSpaceName))]
                                            )
                                        }
                                    )
                                    .id(item.id)
                                }
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        // Attach inside each column's document so the bridge finds this
                        // exact scroll view when the pointer is over a column or thumbnail.
                        .background(MouseWheelScrolling(commentIDs: column.comments.map(\.id)))
                    }
                    .scrollIndicators(.never)
                    .background(ScrollerHider())
                    .onRemarcChange(of: keyboardScrollTarget) { target in
                        guard let target, let itemID = scrollItemID(for: target) else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(itemID)
                        }
                    }
                }

                if column.comments.isEmpty && !showColumnBorderHighlight {
                    Text(column.kind.emptyText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.4))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                }

                if let expanded = activeExpandedGroup {
                    let isOverlayDropTarget = dropController.activeTarget == .tray(expanded.group.id)
                    CardGroupTrayOverlayView(
                        group: expanded.group,
                        comments: expanded.members,
                        status: column.kind.targetStatus,
                        colorScheme: colorScheme,
                        maxHeight: max(140, columnBodyHeight - 16),
                        isRenaming: renamingGroupID == expanded.group.id,
                        isDropHighlighted: isOverlayDropTarget,
                        dropPrompt: isOverlayDropTarget ? L10n.tr("Drop to add to \"\(expanded.group.name)\"") : nil,
                        actions: trayActions,
                        onStartRename: { renamingGroupID = expanded.group.id },
                        onEndRename: {
                            if renamingGroupID == expanded.group.id { renamingGroupID = nil }
                            if cardDragState.pendingRenameGroupID == expanded.group.id {
                                cardDragState.pendingRenameGroupID = nil
                            }
                            scheduleCollapseIfNeeded()
                        },
                        onHoverOverlay: { hovering in
                            handleOverlayHover(hovering)
                        },
                        onStatusMenuOpenChanged: { open in
                            isOverlayMenuOpen = open
                            if !open { scheduleCollapseIfNeeded() }
                        },
                        onDragHeader: {
                            cardDragState.beginGroupDrag(
                                groupID: expanded.group.id,
                                status: column.kind.targetStatus
                            )
                            return NSItemProvider(
                                object: CommentListQuery.groupDragPayload(
                                    groupID: expanded.group.id,
                                    status: column.kind.targetStatus
                                ) as NSString
                            )
                        },
                        onMeasuredHeight: { height in
                            measuredOverlayHeight = height
                        },
                        cardView: { comment in
                            cardView(comment, false) {
                                collapseOverlayImmediately()
                            }
                        }
                    )
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear {
                                    expandedOverlayFrame = geo.frame(in: .named(coordinateSpaceName))
                                }
                                .onRemarcChange(of: geo.frame(in: .named(coordinateSpaceName))) { frame in
                                    expandedOverlayFrame = frame
                                }
                        }
                    )
                    .padding(.horizontal, 8)
                    .padding(.top, overlayTopOffset(for: expanded.group.id))
                    .zIndex(20)
                    .transition(.opacity)
                }
            }
            .coordinateSpace(name: coordinateSpaceName)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { columnBodyHeight = geo.size.height }
                        .onRemarcChange(of: geo.size.height) { newHeight in
                            columnBodyHeight = newHeight
                        }
                }
            )
            .onPreferenceChange(BoardTrayFramesKey.self) { frames in
                trayFrames = frames
            }
            .onPreferenceChange(BoardCardFramesKey.self) { frames in
                cardFrames = frames
            }
            .onDrop(
                of: [.plainText],
                delegate: BoardColumnDropDelegate(
                    column: column,
                    expandedGroupID: activeExpandedGroup?.group.id,
                    expandedOverlayFrame: expandedOverlayFrame,
                    trayFrames: trayFrames,
                    cardFrames: cardFrames,
                    cardDragState: cardDragState,
                    persistence: persistence,
                    controller: dropController
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.remarcBoardColumnSurface(for: colorScheme))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    showColumnBorderHighlight ? statusColor : Color.remarcHairline(for: colorScheme),
                    lineWidth: showColumnBorderHighlight ? 1.5 : 1
                )
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(.easeInOut(duration: 0.15), value: showColumnBorderHighlight)
        .onRemarcChange(of: cardDragState.draggingCommentID) { draggingID in
            if draggingID == nil {
                dropController.reset()
                if !shouldKeepOverlayOpen {
                    collapseOverlayImmediately()
                }
            }
        }
        .onRemarcChange(of: cardDragState.draggingGroup?.0) { groupID in
            if groupID == nil {
                dropController.reset()
            }
        }
        .onRemarcChange(of: cardDragState.pendingRenameGroupID) { _ in
            checkPendingRename()
        }
        .onRemarcChange(of: column.items.map(\.id)) { _ in
            checkPendingRename()
            if let expanded = expandedGroupID {
                let stillExists = column.items.contains {
                    if case .group(let group, _) = $0 { return group.id == expanded }
                    return false
                }
                if !stillExists {
                    collapseOverlayImmediately()
                }
            }
        }
        .onDisappear {
            dropController.reset()
            collapseOverlayImmediately()
        }
    }
}

// MARK: - Board Card Drag State

@MainActor
final class BoardCardDragState: ObservableObject {
    @Published var draggingCommentID: UUID?
    @Published var draggingGroup: (UUID, CommentStatus)?
    @Published var pendingRenameGroupID: UUID?

    private var cleanupTask: Task<Void, Never>?
    private var isCommittingDrop = false

    func beginDrag(commentID: UUID) {
        draggingGroup = nil
        draggingCommentID = commentID
        startMouseReleaseWatch()
    }

    func beginGroupDrag(groupID: UUID, status: CommentStatus) {
        draggingCommentID = nil
        draggingGroup = (groupID, status)
        startMouseReleaseWatch()
    }

    private func startMouseReleaseWatch() {
        cleanupTask?.cancel()
        isCommittingDrop = false
        cleanupTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard self.draggingCommentID != nil || self.draggingGroup != nil else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    if (self.draggingCommentID != nil || self.draggingGroup != nil) && !self.isCommittingDrop {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            self.reset()
                        }
                    }
                    return
                }
            }
        }
    }

    func beginCommit() {
        isCommittingDrop = true
    }

    func finishDrop(commentID: UUID, targetStatus: CommentStatus, persistence: CommentStore) {
        defer { reset() }
        guard let existing = persistence.activeComments.first(where: { $0.id == commentID }),
              existing.status != targetStatus else {
            return
        }
        persistence.setCommentStatus(commentID, to: targetStatus)
    }

    func finishGroupDrop(
        groupID: UUID,
        from sourceStatus: CommentStatus,
        to targetStatus: CommentStatus,
        persistence: CommentStore
    ) {
        defer { reset() }
        guard sourceStatus != targetStatus else { return }
        let ids = persistence.activeComments
            .filter { $0.groupID == groupID && $0.status == sourceStatus }
            .map(\.id)
        guard !ids.isEmpty else { return }
        let previous = persistence.setCommentStatuses(ids, to: targetStatus)
        guard !previous.isEmpty else { return }
        ToastManager.shared.show(
            L10n.tr("Set \(previous.count) cards to \(targetStatus.label)"),
            undo: {
                persistence.restoreCommentStatuses(previous)
            },
            duration: 5
        )
    }

    func reset() {
        cleanupTask?.cancel()
        cleanupTask = nil
        isCommittingDrop = false
        draggingCommentID = nil
        draggingGroup = nil
    }
}

struct CommentDropTargetModifier: ViewModifier {
    let enabled: Bool
    @Binding var isTargeted: Bool
    let targetStatus: CommentStatus
    let cardDragState: BoardCardDragState
    let persistence: CommentStore

    func body(content: Content) -> some View {
        if enabled {
            content.onDrop(of: [.plainText], isTargeted: $isTargeted) { providers in
                guard cardDragState.draggingCommentID != nil || cardDragState.draggingGroup != nil else {
                    return false
                }
                guard let provider = providers.first else {
                    cardDragState.reset()
                    return false
                }
                cardDragState.beginCommit()
                let dragState = cardDragState
                let store = persistence
                let destinationStatus = targetStatus
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    let payload = object as? String
                    let commentID = payload.flatMap(CommentListQuery.commentID(fromDragPayload:))
                    let groupDrag = payload.flatMap(CommentListQuery.groupDrag(fromPayload:))
                    Task { @MainActor in
                        if let commentID {
                            dragState.finishDrop(commentID: commentID, targetStatus: destinationStatus, persistence: store)
                        } else if let (groupID, sourceStatus) = groupDrag {
                            dragState.finishGroupDrop(
                                groupID: groupID,
                                from: sourceStatus,
                                to: destinationStatus,
                                persistence: store
                            )
                        } else {
                            dragState.reset()
                        }
                    }
                }
                return true
            }
        } else {
            content
        }
    }
}

// MARK: - Board Mode Switch Button

private struct BoardModeSwitchButton: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let title: String
    let count: Int
    let isSelected: Bool
    let selectedTint: Color
    let colorScheme: ColorScheme
    var isDropHighlighted: Bool = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var effectiveHover: Bool { isEnabled && isHovered }

    var body: some View {
        let primaryColor = Color.remarcPrimary(for: colorScheme)

        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected
                        ? selectedTint.opacity(0.75)
                        : (isDropHighlighted ? primaryColor.opacity(0.8) : Color.primary.opacity(0.5)))
            }
            .foregroundStyle(isSelected
                ? selectedTint
                : (isDropHighlighted ? primaryColor : Color.primary.opacity(0.7)))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected
                        ? Color.remarcSegmentSelected(for: colorScheme)
                        : (isDropHighlighted
                            ? primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.14)
                            : (effectiveHover ? Color.remarcNeutralFill(for: colorScheme) : Color.clear)))
                    .shadow(color: isSelected ? Color.black.opacity(0.10) : .clear, radius: 2, x: 0, y: 1)
            )
            .overlay {
                if isDropHighlighted {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(primaryColor, lineWidth: 1.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(L10n.tr("\(title), \(count) comments")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
        .animation(.easeInOut(duration: 0.15), value: isDropHighlighted)
    }
}

// MARK: - Toolbar Menu Label

/// Mirrors `RemarcToolbarButtonStyle` so a borderless `Menu` matches icon footer buttons.
private struct ToolbarMenuLabel: View {
    let icon: String
    let colorScheme: ColorScheme
    @State private var isHovered = false

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isHovered
                ? Color.remarcPrimary(for: colorScheme)
                : Color.remarcIconRest(for: colorScheme))
            .frame(minWidth: 30, minHeight: 28, maxHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.remarcToolbarButtonSurface(for: colorScheme, highlighted: isHovered))
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}

// MARK: - Search Field Arrow Keys

/// Up/Down in the search field move the card selection instead of the caret.
/// Ventura keeps plain text-field behavior; `onKeyPress` is macOS 14+.
private struct SearchFieldArrowKeys: ViewModifier {
    let onMove: (Int) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 14, *) {
            content
                .onKeyPress(.downArrow) {
                    onMove(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    onMove(-1)
                    return .handled
                }
        } else {
            content
        }
    }
}

// MARK: - Hover Tint Button

private struct HoverTintButton: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let icon: String
    let iconSize: CGFloat
    let frameSize: CGFloat
    let defaultColor: Color
    let hoverColor: Color
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let fill: Color = colorScheme == .dark
            ? .white.opacity(isHovered ? 0.08 : 0)
            : .black.opacity(isHovered ? 0.06 : 0)
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
                .foregroundStyle(isHovered ? hoverColor : defaultColor)
                .frame(width: frameSize, height: frameSize)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(fill)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}

// MARK: - Tertiary Link Button Style

/// Low-emphasis inline text link: tints to the brand color on hover and press,
/// no background fill. Used for secondary "go to settings" style affordances.
private struct TertiaryLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TertiaryLinkView(isPressed: configuration.isPressed, label: configuration.label)
    }
}

private struct TertiaryLinkView<Label: View>: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let isPressed: Bool
    let label: Label
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        label
            .foregroundStyle(isHovered || isPressed
                ? Color.remarcPrimary(for: colorScheme)
                : .primary.opacity(0.5))
            .opacity(isPressed ? 0.7 : 1.0)
            .onHover { isHovered = $0 }
            .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}

// MARK: - Scroller Hider

/// Custom NSView that disables the enclosing NSScrollView's scrollers during
/// `viewDidMoveToWindow()` and `layout()` — before the first display pass.
/// This prevents the scroller from reserving width on the initial tile().
/// Hiding indicators must preserve native momentum and vertical edge bounce.
struct ScrollerHider: NSViewRepresentable {
    final class ScrollerKillerView: NSView {
        private var didDisable = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            disableEnclosingScroller()
        }

        override func layout() {
            super.layout()
            disableEnclosingScroller()
        }

        private func disableEnclosingScroller() {
            guard !didDisable else { return }
            var current: NSView? = superview
            while let v = current {
                if let scrollView = v as? NSScrollView {
                    scrollView.hasVerticalScroller = false
                    scrollView.hasHorizontalScroller = false
                    scrollView.scrollerStyle = .overlay
                    scrollView.verticalScrollElasticity = .allowed
                    scrollView.horizontalScrollElasticity = .none
                    scrollView.usesPredominantAxisScrolling = true
                    scrollView.automaticallyAdjustsContentInsets = false
                    scrollView.contentInsets = NSEdgeInsetsZero
                    scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
                    scrollView.verticalScroller?.removeFromSuperview()
                    scrollView.horizontalScroller?.removeFromSuperview()
                    scrollView.tile()
                    didDisable = true
                    return
                }
                current = v.superview
            }
        }
    }

    func makeNSView(context: Context) -> NSView {
        let view = ScrollerKillerView(frame: .zero)
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
