import AppKit
import CoreLocalization
import CorePlatform
import CoreTheme
import CoreUI
import FeatureComments
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Session Sidebar

/// Permanent session navigation beside the original-width comment pane.
struct SessionSidebarView: View {
    var onSelect: () -> Void = {}
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var persistence = AppServices.shared.comments
    @ObservedObject private var popoverController = MenuBarPopoverController.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var renamingSessionID: UUID?
    @State private var renameText: String = ""
    @State private var pendingNewSessionID: UUID?
    @State private var deletingSessionIDs: Set<UUID> = []
    @State private var searchText = ""
    @StateObject private var dragState = SessionDragState()
    @FocusState private var isSearchFocused: Bool

    private var isDragEnabled: Bool {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && renamingSessionID == nil
    }

    private var visibleSessions: [Session] {
        if isDragEnabled, let ordered = dragState.orderedSessions {
            return ordered
        }
        let ordered = persistence.activeSessions
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ordered.filter {
            $0.id == renamingSessionID || query.isEmpty || displayName($0).localizedStandardContains(query)
        }
    }

    private func displayName(_ session: Session) -> String {
        session.isInbox ? L10n.tr("Inbox") : session.name
    }

    var body: some View {
        let counts = CommentListQuery.sessionCounts(of: persistence.allComments)
        VStack(spacing: 0) {
            searchHeader

            GeometryReader { scrollGeo in
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 2) {
                            let sessions = visibleSessions
                            ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                                if index > 0,
                                   sessions[index - 1].isPinned,
                                   !sessions[index - 1].isInbox,
                                   !session.isPinned,
                                   !session.isInbox {
                                    Rectangle()
                                        .fill(Color.remarcHairline(for: colorScheme))
                                        .frame(height: 1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                }
                                if renamingSessionID == session.id {
                                    inlineRenameField(for: session)
                                        .padding(.horizontal, 4)
                                        .frame(minHeight: 30)
                                        .id(session.id)
                                } else {
                                    sessionRow(for: session, counts: counts)
                                        .id(session.id)
                                }
                            }
                            if sessions.isEmpty {
                                Text(L10n.tr("No results"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 12)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity, minHeight: scrollGeo.size.height, alignment: .top)
                        .contentShape(Rectangle())
                        .onDrop(
                            of: [.plainText],
                            delegate: SessionListDropDelegate(
                                isDragEnabled: isDragEnabled,
                                dragState: dragState,
                                persistence: persistence
                            )
                        )
                    }
                    .onAppear {
                        if let activeID = persistence.appState.activeSessionID {
                            proxy.scrollTo(activeID)
                        }
                    }
                    .onRemarcChange(of: popoverController.isVisible) { visible in
                        if visible, let activeID = persistence.appState.activeSessionID {
                            proxy.scrollTo(activeID)
                        } else if !visible {
                            dragState.reset()
                        }
                    }
                    .onRemarcChange(of: persistence.appState.activeSessionID) { newID in
                        guard let newID else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(newID)
                        }
                    }
                    .onRemarcChange(of: renamingSessionID) { sessionID in
                        if let sessionID {
                            dragState.reset()
                            proxy.scrollTo(sessionID)
                        }
                    }
                    .onRemarcChange(of: searchText) { newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            dragState.reset()
                        }
                    }
                    .onDisappear {
                        dragState.reset()
                    }
                }
            }
            .frame(maxHeight: .infinity)

            appVersionFooter
        }
        .frame(width: WorkspaceMetrics.sessionSidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Color.remarcSidebarPanel(for: colorScheme))
        .onRemarcChange(of: isSearchFocused) { focused in
            if focused { popoverController.makeKey() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("remarc.sessions.sidebar")
    }

    private var searchHeader: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.tr("Search sessions…"), text: $searchText)
                    .textFieldStyle(.plain)
                    .frame(minWidth: 0)
                    .focused($isSearchFocused)
                    .onExitCommand {
                        searchText = ""
                        isSearchFocused = false
                    }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.tr("Clear search"))
                }
            }
            .font(.system(size: 11))
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.remarcSidebarControlFill(for: colorScheme)))
            .accessibilityIdentifier("remarc.sessions.search")

            newSessionButton
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    /// Fixed below the scrolling session list in both panel and detached modes.
    private var appVersionFooter: some View {
        HStack(spacing: 6) {
            RemarcBrandMark(size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppIdentity.current.displayName)
                    .font(.system(size: 10, weight: .medium))
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
                    Text("v\(version)")
                        .font(.system(size: 9, design: .monospaced))
                        .help("\(AppIdentity.current.displayName) v\(version) (\(build ?? "—"))")
                        .accessibilityIdentifier("remarc.app.version")
                }
            }
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Selection

    private func select(_ session: Session) {
        dragState.reset()
        commitActiveRename()
        persistence.setActiveSession(session.id)
        onSelect()
    }

    // MARK: - Session Row

    private func sessionRow(for session: Session, counts: [UUID: CommentListQuery.SessionCounts]) -> some View {
        let canDrag = isDragEnabled && !session.isInbox
        let isDragging = dragState.draggingSessionID == session.id
        return SessionSidebarRow(
            session: session,
            title: displayName(session),
            isActive: persistence.appState.activeSessionID == session.id,
            counts: counts[session.id] ?? CommentListQuery.SessionCounts(),
            colorScheme: colorScheme,
            isBeingDeleted: deletingSessionIDs.contains(session.id),
            canDrag: canDrag,
            isDragging: isDragging,
            onTap: { select(session) },
            onDoubleClick: {
                guard !session.isInbox else { return }
                beginRename(session)
            },
            contextMenu: { sessionContextMenu(for: session) }
        )
        .modifier(SessionRowDragModifier(enabled: canDrag) {
            dragState.beginDrag(sessionID: session.id, currentSessions: persistence.activeSessions)
            return NSItemProvider(object: SessionOrderingPolicy.dragPayload(for: session.id) as NSString)
        })
        .onDrop(
            of: [.plainText],
            delegate: SessionReorderDropDelegate(
                targetSession: session,
                isDragEnabled: isDragEnabled,
                dragState: dragState,
                persistence: persistence
            )
        )
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func sessionContextMenu(for session: Session) -> some View {
        if !session.isInbox {
            Button {
                persistence.setSessionPinned(session.id, to: !session.isPinned)
            } label: {
                Label(session.isPinned ? L10n.tr("Unpin session") : L10n.tr("Pin session"),
                      systemImage: session.isPinned ? "pin.slash" : "pin")
            }
            Divider()
            Button {
                beginRename(session)
            } label: {
                Label(L10n.tr("Rename"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                animateDeleteSession(session.id)
            } label: {
                Label(L10n.tr("Delete"), systemImage: "trash")
            }
        }
    }

    // MARK: - Animated Delete

    private func animateDeleteSession(_ sessionID: UUID) {
        let finishDeletion = {
            deletingSessionIDs.remove(sessionID)
            persistence.deleteSession(sessionID)
        }
        if #available(macOS 14, *) {
            withAnimation(.easeOut(duration: 0.2)) {
                _ = deletingSessionIDs.insert(sessionID)
            } completion: {
                finishDeletion()
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                _ = deletingSessionIDs.insert(sessionID)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                finishDeletion()
            }
        }
    }

    // MARK: - Inline Rename

    private func inlineRenameField(for session: Session) -> some View {
        SessionRenameField(
            text: $renameText,
            brandColor: Color.remarcPrimary(for: colorScheme),
            colorScheme: colorScheme,
            onCommit: {
                commitRename(session)
            },
            onCancel: {
                cancelRename()
            }
        )
    }

    private func beginRename(_ session: Session) {
        renameText = session.name
        renamingSessionID = session.id
    }

    private func commitRename(_ session: Session) {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            persistence.renameSession(session.id, to: trimmed)
        }
        renamingSessionID = nil
        pendingNewSessionID = nil
    }

    private func cancelRename() {
        // If this was a pending new session with no name committed, delete it
        if let newID = pendingNewSessionID, newID == renamingSessionID {
            persistence.deleteSession(newID)
            pendingNewSessionID = nil
        }
        renamingSessionID = nil
    }

    /// Commit any active rename before switching or creating a session.
    private func commitActiveRename() {
        guard let sessionID = renamingSessionID,
              let session = persistence.activeSessions.first(where: { $0.id == sessionID }) else { return }
        commitRename(session)
    }

    // MARK: - New Session Button

    private var newSessionButton: some View {
        NewSessionButton(
            colorScheme: colorScheme,
            suppressHover: renamingSessionID != nil,
            onCreate: {
                createNewSession()
            }
        )
    }

    private func createNewSession() {
        commitActiveRename()
        searchText = ""
        isSearchFocused = false
        let name = SessionNaming.nextName()
        guard let session = persistence.createSession(name: name) else { return }
        persistence.setActiveSession(session.id)
        pendingNewSessionID = session.id
        beginRename(session)
        onSelect()
    }
}

// MARK: - Session Row

private struct SessionSidebarRow<MenuContent: View>: View {
    let session: Session
    let title: String
    let isActive: Bool
    let counts: CommentListQuery.SessionCounts
    let colorScheme: ColorScheme
    var isBeingDeleted: Bool = false
    var canDrag: Bool = false
    var isDragging: Bool = false
    let onTap: () -> Void
    let onDoubleClick: () -> Void
    @ViewBuilder let contextMenu: () -> MenuContent

    @State private var isHovered = false
    @State private var lastClickDate: Date?

    private var summaryText: String {
        L10n.tr("\(title) · To do \(counts.active) · On hold \(counts.deferred) · Snippets \(counts.snippets)")
    }

    var body: some View {
        let brandColor = Color.remarcPrimary(for: colorScheme)
        let selectionTextColor = Color.remarcSidebarSelectionText(for: colorScheme)
        HStack(spacing: 4) {
            leadingIcon(selectionTextColor: selectionTextColor)

            // Let the title draw at its natural width, then clip inside
            // the space left by the icon and count without an ellipsis.
            Color.clear
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    Text(title)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .fixedSize(horizontal: true, vertical: false)
                }
                .clipped()
                .accessibilityHidden(true)

            countBadge
        }
        .foregroundStyle(isActive ? selectionTextColor : .primary.opacity(0.82))
        .padding(.leading, 11)
        .padding(.trailing, 4)
        .frame(height: 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive
                    ? Color.remarcSidebarSelection(for: colorScheme)
                    : (isHovered ? Color.remarcSidebarHover(for: colorScheme) : Color.clear))
        )
        .overlay(alignment: .leading) {
            if isActive {
                RoundedRectangle(cornerRadius: 1)
                    .fill(brandColor)
                    .frame(width: 2.5)
                    .padding(.vertical, 7)
            }
        }
        .overlay(alignment: .leading) {
            if canDrag && (isHovered || isDragging) {
                SessionDragGrip()
                    .foregroundStyle(isActive ? selectionTextColor.opacity(0.55) : .primary.opacity(0.35))
                    .padding(.leading, 3.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            if isDragging {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        brandColor.opacity(0.6),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: handleClick)
        .help(summaryText)
        .contextMenu { contextMenu() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(summaryText)
        .accessibilityHint(session.isPinned ? L10n.tr("Pinned session") : "")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onTap() }
        .accessibilityIdentifier("remarc.session.\(session.id.uuidString)")
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .opacity(isBeingDeleted ? 0 : (isDragging ? 0.4 : 1))
        .frame(height: isBeingDeleted ? 0 : nil)
        .clipped()
    }

    /// Session icon with the pinned mark laid over its corner, so pinning
    /// costs the title no width.
    private func leadingIcon(selectionTextColor: Color) -> some View {
        Group {
            if session.isInbox {
                Image(systemName: "tray")
                    .font(.system(size: 11))
            } else if session.origin == .manual {
                Image(systemName: "folder")
                    .font(.system(size: 11))
            } else {
            }
        }
        .foregroundStyle(isActive ? selectionTextColor : .secondary)
        .frame(width: 16, height: 16)
        .overlay(alignment: .bottomTrailing) {
            if session.isPinned && !session.isInbox {
                Circle()
                    .fill(isActive ? selectionTextColor : Color.remarcIconRest(for: colorScheme))
                    .frame(width: 7, height: 7)
                    .overlay(Circle().strokeBorder(Color.remarcSidebarRowKnockout(for: colorScheme), lineWidth: 1))
                    .offset(x: 2, y: 1.5)
                    .accessibilityHidden(true)
            }
        }
    }

    private var countBadge: some View {
        let activeCount = counts.active
        return Text("\(activeCount)")
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(activeCount == 0
                ? AnyShapeStyle(.primary.opacity(0.28))
                : isActive ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.remarcSidebarBadgeText(for: colorScheme)))
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 15)
            .background(
                Capsule().fill(activeCount == 0
                    ? Color.clear
                    : isActive ? Color.remarcButtonBase(for: colorScheme) : Color.remarcSidebarControlFill(for: colorScheme))
            )
            .fixedSize()
            .accessibilityHidden(true)
    }

    /// A single click selects immediately; a following click opens rename.
    private func handleClick() {
        let now = Date()
        if let last = lastClickDate, now.timeIntervalSince(last) < NSEvent.doubleClickInterval {
            lastClickDate = nil
            onDoubleClick()
        } else {
            lastClickDate = now
            onTap()
        }
    }
}

// MARK: - Inline Rename Field

/// A text field that replaces a sidebar row during inline rename.
/// Commits on Enter or focus loss, cancels on Esc or empty text.
private struct SessionRenameField: View {
    @ObservedObject private var localization = LocalizationManager.shared
    @Binding var text: String
    let brandColor: Color
    let colorScheme: ColorScheme
    let onCommit: () -> Void
    let onCancel: () -> Void

    @FocusState private var isFocused: Bool
    @State private var clickMonitor: Any?

    var body: some View {
        TextField(L10n.tr("Session name"), text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(brandColor.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(brandColor.opacity(0.4), lineWidth: 1)
            )
            .frame(maxWidth: .infinity)
            .focused($isFocused)
            .onAppear {
                // Ensure the panel is key so the field editor draws the caret.
                // Non-activating panels don't auto-become-key from button clicks.
                MenuBarPopoverController.shared.makeKey()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    isFocused = true
                }
                // Install click-outside monitor: any click not on a text field
                // resigns first responder, triggering focus-loss commit.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                        if let window = event.window,
                           let hitView = window.contentView?.hitTest(event.locationInWindow) {
                            var view: NSView? = hitView
                            while let v = view {
                                if v is NSTextField { return event }
                                view = v.superview
                            }
                        }
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        return event
                    }
                }
            }
            .onDisappear {
                if let monitor = clickMonitor {
                    NSEvent.removeMonitor(monitor)
                    clickMonitor = nil
                }
            }
            .onSubmit {
                handleCommit()
            }
            .onExitCommand(perform: onCancel)
            .onRemarcChange(of: isFocused) { focused in
                if !focused {
                    handleCommit()
                }
            }
    }

    private func handleCommit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            onCancel()
        } else {
            onCommit()
        }
    }
}

// MARK: - New Session Button

/// Compact "+" in the fixed sidebar header.
private struct NewSessionButton: View {
    @ObservedObject private var localization = LocalizationManager.shared
    let colorScheme: ColorScheme
    var suppressHover: Bool = false
    let onCreate: () -> Void

    @State private var isHovered = false

    private var effectiveHover: Bool { isHovered && !suppressHover }

    var body: some View {
        let brandColor = Color.remarcPrimary(for: colorScheme)

        Button(action: onCreate) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(effectiveHover ? brandColor : .primary.opacity(0.55))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(effectiveHover ? brandColor.opacity(0.12) : Color.remarcSidebarControlFill(for: colorScheme))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.tr("New session"))
        .accessibilityIdentifier("remarc.sessions.new")
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: effectiveHover)
        .help(L10n.tr("New session"))
    }
}

// MARK: - Session Naming

/// Generates sequential session names: "Session A", "Session B", ..., "Session Z", "Session AA", ...
@MainActor
enum SessionNaming {
    static func nextName() -> String {
        let existingNames = Set(AppServices.shared.comments.activeSessions.map(\.name))
        for i in 0... {
            let name = "Session \(letterLabel(for: i))"
            if !existingNames.contains(name) { return name }
        }
        return L10n.tr("Session") // Fallback (unreachable)
    }

    private static func letterLabel(for index: Int) -> String {
        var n = index
        var result = ""
        repeat {
            result = String(Character(UnicodeScalar(65 + (n % 26))!)) + result
            n = n / 26 - 1
        } while n >= 0
        return result
    }
}

// MARK: - Session Drag Reordering

/// Six-dot grip shown on hover at the leading edge of draggable session rows.
private struct SessionDragGrip: View {
    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2) {
                    Circle().frame(width: 2, height: 2)
                    Circle().frame(width: 2, height: 2)
                }
            }
        }
    }
}

private struct SessionRowDragModifier: ViewModifier {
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

@MainActor
private final class SessionDragState: ObservableObject {
    @Published var draggingSessionID: UUID?
    @Published var orderedSessions: [Session]?

    private var cleanupTask: Task<Void, Never>?
    private var isCommittingDrop = false

    func beginDrag(sessionID: UUID, currentSessions: [Session]) {
        cleanupTask?.cancel()
        isCommittingDrop = false
        draggingSessionID = sessionID
        orderedSessions = currentSessions
        debugLog("SessionSidebar: drag started session=\(sessionID.uuidString)")
        cleanupTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard self.draggingSessionID != nil else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    if let cancelledID = self.draggingSessionID, !self.isCommittingDrop {
                        debugLog("SessionSidebar: drag cancelled reset session=\(cancelledID.uuidString)")
                        withAnimation(.easeInOut(duration: 0.15)) {
                            self.reset()
                        }
                    }
                    return
                }
            }
        }
    }

    func canDrop(onto targetSession: Session) -> Bool {
        guard let draggedID = draggingSessionID,
              let sessions = orderedSessions,
              let dragged = sessions.first(where: { $0.id == draggedID }) else {
            return false
        }
        return !dragged.isInbox && !targetSession.isInbox && dragged.isPinned == targetSession.isPinned
    }

    func previewMove(to targetSession: Session) {
        guard let draggedID = draggingSessionID,
              draggedID != targetSession.id,
              var sessions = orderedSessions,
              let fromIndex = sessions.firstIndex(where: { $0.id == draggedID }),
              let toIndex = sessions.firstIndex(where: { $0.id == targetSession.id }) else {
            return
        }
        let dragged = sessions[fromIndex]
        guard !dragged.isInbox, !targetSession.isInbox, dragged.isPinned == targetSession.isPinned else {
            return
        }
        withAnimation(.easeInOut(duration: 0.15)) {
            let moved = sessions.remove(at: fromIndex)
            sessions.insert(moved, at: toIndex)
            orderedSessions = sessions
        }
    }

    func beginCommit() {
        isCommittingDrop = true
    }

    func commitDrop(draggedID: UUID, targetSession: Session? = nil, persistence: CommentStore) {
        let hadPreview = orderedSessions != nil
        let snapshot = orderedSessions ?? persistence.activeSessions
        defer { reset() }
        guard let dragged = snapshot.first(where: { $0.id == draggedID }),
              !dragged.isInbox else {
            return
        }
        if let targetSession {
            guard !targetSession.isInbox, dragged.isPinned == targetSession.isPinned else {
                return
            }
        } else {
            guard hadPreview else { return }
        }
        let group = snapshot.filter { !$0.isInbox && $0.isPinned == dragged.isPinned }
        let destination: Int?
        if hadPreview {
            destination = group.firstIndex(where: { $0.id == draggedID })
        } else if let targetSession {
            destination = group.firstIndex(where: { $0.id == targetSession.id })
        } else {
            destination = nil
        }
        guard let destination else { return }
        debugLog("SessionSidebar: commitDrop session=\(draggedID.uuidString) toGroupIndex=\(destination)")
        persistence.moveSession(draggedID, toGroupIndex: destination)
    }

    func reset() {
        cleanupTask?.cancel()
        cleanupTask = nil
        isCommittingDrop = false
        draggingSessionID = nil
        orderedSessions = nil
    }
}

@MainActor
private struct SessionListDropDelegate: DropDelegate {
    let isDragEnabled: Bool
    let dragState: SessionDragState
    let persistence: CommentStore

    func validateDrop(info: DropInfo) -> Bool {
        isDragEnabled
            && info.hasItemsConforming(to: [.plainText])
            && dragState.draggingSessionID != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isDragEnabled, dragState.draggingSessionID != nil else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard isDragEnabled,
              dragState.draggingSessionID != nil,
              let provider = info.itemProviders(for: [.plainText]).first else {
            return false
        }
        dragState.beginCommit()
        let dragState = self.dragState
        let persistence = self.persistence
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            let payload = object as? String
            let draggedID = payload.flatMap(SessionOrderingPolicy.sessionID(fromDragPayload:))
            Task { @MainActor in
                if let draggedID {
                    dragState.commitDrop(draggedID: draggedID, persistence: persistence)
                } else {
                    dragState.reset()
                }
            }
        }
        return true
    }
}

@MainActor
private struct SessionReorderDropDelegate: DropDelegate {
    let targetSession: Session
    let isDragEnabled: Bool
    let dragState: SessionDragState
    let persistence: CommentStore

    func validateDrop(info: DropInfo) -> Bool {
        isDragEnabled
            && info.hasItemsConforming(to: [.plainText])
            && dragState.canDrop(onto: targetSession)
    }

    func dropEntered(info: DropInfo) {
        guard isDragEnabled else { return }
        dragState.previewMove(to: targetSession)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard isDragEnabled, dragState.canDrop(onto: targetSession) else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard isDragEnabled,
              dragState.canDrop(onto: targetSession),
              let provider = info.itemProviders(for: [.plainText]).first else {
            dragState.reset()
            return false
        }
        dragState.beginCommit()
        let dragState = self.dragState
        let targetSession = self.targetSession
        let persistence = self.persistence
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            let payload = object as? String
            let draggedID = payload.flatMap(SessionOrderingPolicy.sessionID(fromDragPayload:))
            Task { @MainActor in
                if let draggedID {
                    dragState.commitDrop(draggedID: draggedID, targetSession: targetSession, persistence: persistence)
                } else {
                    dragState.reset()
                }
            }
        }
        return true
    }
}
