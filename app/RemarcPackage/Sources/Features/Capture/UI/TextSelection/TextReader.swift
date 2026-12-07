import CorePlatform
import FeatureSettings
import AppKit
import ApplicationServices

/// Reads selected text from any app using a cascading fallback strategy.
/// Method 1: Standard AX `kAXSelectedTextAttribute`
/// Method 2: WebKit text markers (`AXSelectedTextMarkerRange`)
/// Method 3: Passive pasteboard read for copy-on-select terminal renderers
/// Method 4: On-demand clipboard fallback (hotkey / URL only: wait for modifiers,
///           simulate Cmd+C or press Edit->Copy, read, restore)
@MainActor
public final class TextReader {
    enum ModifierReleaseOutcome: Equatable, Sendable {
        case released
        case timedOut
        case interrupted
    }

    /// Distinguishes our own selection probe from a user/other app's Copy event.
    static let syntheticCopyEventTag: Int64 = 0x52454D415243
    static let interferingCopyModifiers: CGEventFlags = [
        .maskCommand,
        .maskShift,
        .maskAlternate,
        .maskControl,
        .maskSecondaryFn,
    ]
    public static let shared = TextReader()

    // Bundle IDs that need AX activation (Electron/Chromium apps)
    private let electronAppPrefixes: Set<String> = [
        "com.google.Chrome",
        "com.microsoft.VSCode",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.electron.",
    ]

    // Terminal and integrated-terminal hosts where apps may publish their own
    // selection to NSPasteboard when the terminal itself owns mouse selection.
    // Claude Code fullscreen rendering does this instead of exposing AX selection.
    private static let passiveSelectionClipboardApps: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.googlecode.iterm2.beta",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "com.mitchellh.ghostty",
        "com.raphamorim.rio",
        "co.zeit.hyper",
        "org.tabby",
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.microsoft.VSCodeExploration",
        "com.visualstudio.code.oss",
        "com.vscodium",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.exafunction.windsurf",
    ]

    private static let passiveSelectionClipboardAppPrefixes: [String] = [
        "com.cmuxterm.",
        "dev.herdr.",
        "com.jetbrains.",
    ]

    private init() {}

    // MARK: - Public API

    static func appMayPublishSelectionToClipboard(bundleID: String) -> Bool {
        passiveSelectionClipboardApps.contains(bundleID)
            || passiveSelectionClipboardAppPrefixes.contains(where: { bundleID.hasPrefix($0) })
    }

    /// Whether the frontmost app may copy selection to the pasteboard itself.
    public func frontmostAppMayPublishSelectionToClipboard() -> Bool {
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return Self.appMayPublishSelectionToClipboard(bundleID: bundleID)
    }

    /// Wait until physically held hotkey modifiers are released before synthesizing Cmd+C,
    /// so held Ctrl/Option/Shift keys are not combined with our synthetic Copy event.
    static func waitForModifiersToRelease(
        currentFlags: () -> CGEventFlags = {
            CGEventSource.flagsState(.hidSystemState)
        },
        isInterrupted: () -> Bool = { false },
        maximumPolls: Int = 50,
        waitForNextPoll: @Sendable () async -> Void = {
            try? await Task.sleep(nanoseconds: 10_000_000)
        },
        afterPoll: () -> Void = {}
    ) async -> ModifierReleaseOutcome {
        var pollsWaited = 0
        for _ in 0..<maximumPolls {
            if Task.isCancelled || isInterrupted() {
                return .interrupted
            }
            if currentFlags().intersection(interferingCopyModifiers).isEmpty {
                if pollsWaited > 0 {
                    await waitForNextPoll()
                    afterPoll()
                    if Task.isCancelled || isInterrupted() {
                        return .interrupted
                    }
                }
                return .released
            }
            pollsWaited += 1
            await waitForNextPoll()
            afterPoll()
        }
        if Task.isCancelled || isInterrupted() {
            return .interrupted
        }
        if currentFlags().intersection(interferingCopyModifiers).isEmpty {
            if pollsWaited > 0 {
                await waitForNextPoll()
                afterPoll()
                if Task.isCancelled || isInterrupted() {
                    return .interrupted
                }
            }
            return .released
        }
        return .timedOut
    }

    /// Read selected text from the frontmost app.
    /// Returns nil if no text is selected.
    public func readSelection() -> (text: String, source: String, bundleID: String?, bounds: CGRect?)? {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            debugLog("TextReader: No frontmost app")
            return nil
        }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier

        // Check if paused or excluded
        if SettingsManager.shared.isPaused { return nil }
        if let bid = bundleID, SettingsManager.shared.excludedAppBundleIDs.contains(bid) { return nil }

        // Activate enhanced AX for all apps - harmless no-op for non-Electron apps,
        // but critical for Chromium/Electron apps we haven't explicitly listed.
        activateElectronAX(pid: pid)

        let appElement = AXUIElementCreateApplication(pid)

        // Get focused element (with fallback to focused window)
        guard let focusedElement = getFocusedElement(appElement: appElement, pid: pid, bundleID: bundleID) else {
            debugLog("TextReader: No focused element in \(bundleID ?? "?")")
            return nil
        }

        // Try cascading methods to get selected text
        guard let text = readText(from: focusedElement) else {
            debugLog("TextReader: No text found (all methods failed) in \(bundleID ?? "?")")
            return nil
        }
        let processed = SettingsManager.shared.normalizeWhitespace ? normalizeWhitespace(text) : text
        guard !processed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let source = getWindowTitle(appElement: appElement, pid: pid) ?? app.localizedName ?? bundleID ?? "Unknown"
        let bounds = getSelectionBounds(focusedElement: focusedElement)

        return (text: processed, source: source, bundleID: bundleID, bounds: bounds)
    }

    /// On-demand selection read (for explicit hotkey or external URL triggers).
    /// Tries Accessibility first, then falls back to an asynchronous clipboard copy
    /// without blocking the main thread or simulating Cmd+C during mouse gestures.
    public func readSelectionViaClipboardAsync(
        waitForModifiersToRelease: Bool = false
    ) async -> (text: String, source: String, bundleID: String?, bounds: CGRect?)? {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            debugLog("readSelectionViaClipboardAsync: no frontmost app")
            return nil
        }
        let bundleID = app.bundleIdentifier
        debugLog("readSelectionViaClipboardAsync: frontmost=\(bundleID ?? "nil")")

        if SettingsManager.shared.isPaused {
            debugLog("readSelectionViaClipboardAsync: paused")
            return nil
        }
        if let bid = bundleID, SettingsManager.shared.excludedAppBundleIDs.contains(bid) {
            debugLog("readSelectionViaClipboardAsync: excluded app \(bid)")
            return nil
        }

        // Try AX first
        debugLog("readSelectionViaClipboardAsync: trying AX...")
        if let result = readSelection() {
            debugLog("readSelectionViaClipboardAsync: AX succeeded")
            return result
        }

        // Clipboard fallback (on-demand only)
        debugLog("readSelectionViaClipboardAsync: AX failed, trying on-demand clipboard fallback...")
        guard let text = await simulateCopyAndReadAsync(waitForModifiersToRelease: waitForModifiersToRelease) else {
            debugLog("readSelectionViaClipboardAsync: clipboard fallback also failed")
            return nil
        }
        let processed = SettingsManager.shared.normalizeWhitespace ? normalizeWhitespace(text) : text
        guard !processed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let source = app.localizedName ?? bundleID ?? "Unknown"
        return (text: processed, source: source, bundleID: bundleID, bounds: nil)
    }

    /// Read text that the frontmost app already placed on the pasteboard during
    /// the current selection gesture. This does not simulate Cmd+C or restore the
    /// clipboard; it only trusts a pasteboard change that happened after the
    /// gesture started.
    public func readSelectionFromPasteboardIfChanged(
        since previousChangeCount: Int?
    ) -> (text: String, source: String, bundleID: String?)? {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            debugLog("readSelectionFromPasteboardIfChanged: no frontmost app")
            return nil
        }

        let bundleID = app.bundleIdentifier

        if SettingsManager.shared.isPaused {
            debugLog("readSelectionFromPasteboardIfChanged: paused")
            return nil
        }
        if let bid = bundleID, SettingsManager.shared.excludedAppBundleIDs.contains(bid) {
            debugLog("readSelectionFromPasteboardIfChanged: excluded app \(bid)")
            return nil
        }
        guard let bid = bundleID, Self.appMayPublishSelectionToClipboard(bundleID: bid) else {
            return nil
        }
        guard let previousChangeCount else {
            debugLog("readSelectionFromPasteboardIfChanged: no gesture pasteboard baseline")
            return nil
        }

        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != previousChangeCount else {
            debugLog("readSelectionFromPasteboardIfChanged: pasteboard unchanged")
            return nil
        }
        guard let text = pasteboard.string(forType: .string) else {
            debugLog("readSelectionFromPasteboardIfChanged: pasteboard changed without string")
            return nil
        }

        let processed = SettingsManager.shared.normalizeWhitespace ? normalizeWhitespace(text) : text
        guard !processed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let source = getWindowTitle(appElement: appElement, pid: app.processIdentifier) ?? app.localizedName ?? bundleID ?? "Unknown"
        debugLog("readSelectionFromPasteboardIfChanged: using pasteboard selection from \(bid)")
        return (text: processed, source: source, bundleID: bundleID)
    }

    // MARK: - Text Normalization

    /// Cleans up terminal soft-wrap artifacts: trims each line and collapses interior runs of spaces.
    private func normalizeWhitespace(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                String(line)
                    .trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
            }
            .joined(separator: "\n")
    }

    // MARK: - Cascading Text Retrieval

    private func readText(from element: AXUIElement) -> String? {
        // Method 1: Standard AX selected text
        if let text = readAXSelectedText(element) {
            return text
        }

        // Method 2: WebKit text markers (Safari, Mail, etc.)
        if let text = readWebKitMarkerText(element) {
            return text
        }

        return nil
    }

    /// Method 1: Standard `kAXSelectedTextAttribute`
    private func readAXSelectedText(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value)
        guard result == .success else {
            debugLog("TextReader: AX selectedText failed (\(result.rawValue))")
            return nil
        }

        if let text = value as? String { return text }
        if let attrText = value as? NSAttributedString { return attrText.string }
        return nil
    }

    /// Method 2: WebKit text markers (`AXSelectedTextMarkerRange` → `AXStringForTextMarkerRange`)
    private func readWebKitMarkerText(_ element: AXUIElement) -> String? {
        var markerValue: CFTypeRef?
        let rangeResult = AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerValue)
        guard rangeResult == .success, let markerRange = markerValue else { return nil }

        var textValue: CFTypeRef?
        let textResult = AXUIElementCopyParameterizedAttributeValue(
            element, "AXStringForTextMarkerRange" as CFString, markerRange, &textValue
        )
        guard textResult == .success else { return nil }

        if let text = textValue as? String {
            debugLog("TextReader: WebKit marker text succeeded")
            return text
        }
        if let attrText = textValue as? NSAttributedString { return attrText.string }
        return nil
    }

    /// On-demand clipboard fallback — wait for physical hotkey modifiers to release,
    /// then simulate Cmd+C (or press Edit->Copy if modifiers stay held), read, and restore.
    private func simulateCopyAndReadAsync(waitForModifiersToRelease: Bool) async -> String? {
        guard let sourcePID = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return nil
        }

        if waitForModifiersToRelease {
            let initialClickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
            let initialRightClickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
            let outcome = await Self.waitForModifiersToRelease(isInterrupted: {
                CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown) != initialClickCount
                    || CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown) != initialRightClickCount
                    || NSWorkspace.shared.frontmostApplication?.processIdentifier != sourcePID
            })
            switch outcome {
            case .released:
                break
            case .interrupted:
                debugLog("simulateCopyAndReadAsync: aborted while waiting for modifier release")
                return nil
            case .timedOut:
                debugLog("simulateCopyAndReadAsync: modifiers still held after timeout, trying AX Copy menu item")
                return await performAXCopyMenuItemAsync(for: sourcePID)
            }
        }

        guard !Task.isCancelled,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID else {
            return nil
        }

        // Construct both events before borrowing the clipboard, so a creation
        // failure leaves the user's contents untouched.
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false) else {
            return nil
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.setIntegerValueField(.eventSourceUserData, value: Self.syntheticCopyEventTag)
        keyUp.setIntegerValueField(.eventSourceUserData, value: Self.syntheticCopyEventTag)

        let keyCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let clickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
        let rightClickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
        return await ClipboardCopyReader.readAsync(from: .general, copy: {
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }, isInterrupted: {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) &- keyCount > 1
                || CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown) != clickCount
                || CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown) != rightClickCount
                || NSWorkspace.shared.frontmostApplication?.processIdentifier != sourcePID
        })
    }

    private func performAXCopyMenuItemAsync(for sourcePID: pid_t) async -> String? {
        guard !Task.isCancelled,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID,
              let copyItem = findEnabledCopyMenuItem(for: sourcePID) else {
            return nil
        }

        let keyCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let clickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
        let rightClickCount = CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
        var actionError: AXError = .success
        let text = await ClipboardCopyReader.readAsync(from: .general, copy: {
            actionError = AXUIElementPerformAction(copyItem, kAXPressAction as CFString)
        }, isInterrupted: {
            actionError != .success
                || CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) != keyCount
                || CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown) != clickCount
                || CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown) != rightClickCount
                || NSWorkspace.shared.frontmostApplication?.processIdentifier != sourcePID
        })
        if actionError != .success {
            debugLog("performAXCopyMenuItemAsync: AXPress failed (\(actionError.rawValue))")
        }
        return text
    }

    private func findEnabledCopyMenuItem(for pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        var menuBarValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarValue) == .success,
              let menuBar = menuBarValue else {
            return nil
        }
        var menuBarItemsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &menuBarItemsValue) == .success,
              let menuBarItems = menuBarItemsValue as? [AXUIElement] else {
            return nil
        }
        for barItem in menuBarItems {
            var submenuChildrenValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(barItem, kAXChildrenAttribute as CFString, &submenuChildrenValue) == .success,
                  let submenus = submenuChildrenValue as? [AXUIElement] else {
                continue
            }
            for menu in submenus {
                var itemsValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsValue) == .success,
                      let items = itemsValue as? [AXUIElement] else {
                    continue
                }
                for item in items {
                    var cmdCharValue: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(item, kAXMenuItemCmdCharAttribute as CFString, &cmdCharValue) == .success,
                          let cmdChar = cmdCharValue as? String,
                          cmdChar.caseInsensitiveCompare("c") == .orderedSame else {
                        continue
                    }
                    var modifiersValue: CFTypeRef?
                    let modifiersResult = AXUIElementCopyAttributeValue(
                        item, kAXMenuItemCmdModifiersAttribute as CFString, &modifiersValue
                    )
                    let modifiers: UInt32
                    if modifiersResult == .success, let number = modifiersValue as? NSNumber {
                        modifiers = number.uint32Value
                    } else {
                        modifiers = 0
                    }
                    guard modifiers == 0 else { continue }

                    var enabledValue: CFTypeRef?
                    if AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledValue) == .success,
                       let enabled = enabledValue as? Bool, !enabled {
                        return nil
                    }
                    return item
                }
            }
        }
        return nil
    }

    // MARK: - Focused Element

    private func getFocusedElement(appElement: AXUIElement, pid: pid_t, bundleID: String?) -> AXUIElement? {
        var focusedValue: CFTypeRef?
        var result = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedValue)

        // Fallback: try focused window
        if result != .success {
            result = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue)
        }

        guard result == .success, let focused = focusedValue else { return nil }

        let element = focused as! AXUIElement

        // For apps like Word/Excel: touch descendants to force AX initialization, then re-query
        touchDescendants(element, depth: 4)

        // Re-fetch after touching
        var refetchedValue: CFTypeRef?
        let refetchResult = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &refetchedValue)
        if refetchResult == .success, let refetched = refetchedValue {
            return (refetched as! AXUIElement)
        }

        return element
    }

    private func touchDescendants(_ element: AXUIElement, depth: Int) {
        guard depth > 0 else { return }
        var children: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        guard result == .success, let childArray = children as? [AXUIElement] else { return }
        for child in childArray.prefix(8) {
            touchDescendants(child, depth: depth - 1)
        }
    }

    // MARK: - Electron/Chromium AX Activation

    private func isElectronApp(_ bundleID: String) -> Bool {
        electronAppPrefixes.contains(where: { bundleID.hasPrefix($0) })
    }

    private func activateElectronAX(pid: pid_t) {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, true as CFTypeRef)
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, true as CFTypeRef)
    }

    // MARK: - Window Title

    private func getWindowTitle(appElement: AXUIElement, pid: pid_t) -> String? {
        var windowValue: CFTypeRef?
        let windowResult = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
        guard windowResult == .success, let window = windowValue else {
            return NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }?.localizedName
        }

        let windowElement = window as! AXUIElement
        var titleValue: CFTypeRef?
        let titleResult = AXUIElementCopyAttributeValue(windowElement, kAXTitleAttribute as CFString, &titleValue)
        if titleResult == .success, let title = titleValue as? String, !title.isEmpty {
            let appName = NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }?.localizedName ?? ""
            if !appName.isEmpty && title != appName {
                return "\(appName) — \(title)"
            }
            return title
        }

        return NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }?.localizedName
    }

    // MARK: - Selection Bounds

    private func getSelectionBounds(focusedElement: AXUIElement) -> CGRect? {
        var rangeValue: CFTypeRef?
        let rangeResult = AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextRangeAttribute as CFString, &rangeValue)
        guard rangeResult == .success, let range = rangeValue else { return nil }

        var boundsValue: CFTypeRef?
        let boundsResult = AXUIElementCopyParameterizedAttributeValue(
            focusedElement, kAXBoundsForRangeParameterizedAttribute as CFString, range, &boundsValue
        )
        guard boundsResult == .success, let bounds = boundsValue else { return nil }

        var axRect = CGRect.zero
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &axRect) else { return nil }

        // AX returns top-left origin (Quartz coordinates).
        // Convert to AppKit bottom-left origin.
        guard let screenHeight = NSScreen.screens.first?.frame.height else { return nil }
        let flippedY = screenHeight - axRect.origin.y - axRect.size.height
        return CGRect(x: axRect.origin.x, y: flippedY, width: axRect.size.width, height: axRect.size.height)
    }
}
