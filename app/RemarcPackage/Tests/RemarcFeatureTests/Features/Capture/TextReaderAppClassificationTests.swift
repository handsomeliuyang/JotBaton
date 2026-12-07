@testable import RemarcFeature
import CoreGraphics
import Testing

@MainActor
@Suite("TextReader app classification and on-demand copy")
struct TextReaderAppClassificationTests {
    @Test("Claude Code terminal hosts can publish selection to pasteboard")
    func terminalHostsMayPublishSelectionToClipboard() {
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "dev.warp.Warp-Stable"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.apple.Terminal"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.googlecode.iterm2"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.mitchellh.ghostty"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.cmuxterm.app"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "dev.herdr.app"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.microsoft.VSCode"))
        #expect(TextReader.appMayPublishSelectionToClipboard(bundleID: "com.todesktop.230313mzl4w4u92"))
    }

    @Test("Non-terminal apps do not use passive pasteboard fallback")
    func nonTerminalAppsDoNotUsePassivePasteboardFallback() {
        #expect(!TextReader.appMayPublishSelectionToClipboard(bundleID: "com.apple.finder"))
        #expect(!TextReader.appMayPublishSelectionToClipboard(bundleID: "company.thebrowser.Browser"))
    }

    @Test("Modifier release returns immediately when no interfering modifiers are held")
    func modifierReleaseImmediateWhenClear() async {
        var polls = 0
        let outcome = await TextReader.waitForModifiersToRelease(
            currentFlags: { .maskAlphaShift },
            maximumPolls: 5,
            waitForNextPoll: {},
            afterPoll: { polls += 1 }
        )
        #expect(outcome == .released)
        #expect(polls == 0)
    }

    @Test("Modifier release waits until held hotkey modifiers clear, then settles once")
    func modifierReleaseWaitsForHotkeyModifiers() async {
        var polls = 0
        let outcome = await TextReader.waitForModifiersToRelease(
            currentFlags: {
                polls < 3 ? [.maskControl, .maskAlternate] : []
            },
            maximumPolls: 10,
            waitForNextPoll: {},
            afterPoll: { polls += 1 }
        )
        #expect(outcome == .released)
        #expect(polls == 4)
    }

    @Test("Modifier release times out when modifiers remain held")
    func modifierReleaseTimesOut() async {
        var polls = 0
        let outcome = await TextReader.waitForModifiersToRelease(
            currentFlags: { [.maskControl, .maskAlternate] },
            maximumPolls: 4,
            waitForNextPoll: {},
            afterPoll: { polls += 1 }
        )
        #expect(outcome == .timedOut)
        #expect(polls == 4)
    }

    @Test("Modifier release aborts immediately on interruption")
    func modifierReleaseAbortsOnInterruption() async {
        var polls = 0
        let outcome = await TextReader.waitForModifiersToRelease(
            currentFlags: { [.maskSecondaryFn, .maskCommand] },
            isInterrupted: { polls >= 2 },
            maximumPolls: 10,
            waitForNextPoll: {},
            afterPoll: { polls += 1 }
        )
        #expect(outcome == .interrupted)
        #expect(polls == 2)
    }
}
