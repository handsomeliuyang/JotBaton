@testable import CoreUI
@testable import RemarcFeature
import AppKit
import Combine
import XCTest

@MainActor
final class VenturaCompatibilityTests: XCTestCase {
    func testArrowKeysLeaveTextEditingAndModifiedShortcutsAlone() throws {
        func event(_ key: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key
            ))
        }
        XCTAssertEqual(ArrowKeyNavigationView.direction(for: try event(125), firstResponder: nil), 1)
        XCTAssertEqual(ArrowKeyNavigationView.direction(for: try event(126), firstResponder: nil), -1)
        XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(123), firstResponder: nil))
        XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(124), firstResponder: nil))
        XCTAssertEqual(ArrowKeyNavigationView.arrowDirection(for: try event(123), firstResponder: nil), .left)
        XCTAssertEqual(ArrowKeyNavigationView.arrowDirection(for: try event(124), firstResponder: nil), .right)
        XCTAssertEqual(ArrowKeyNavigationView.arrowDirection(for: try event(125), firstResponder: nil), .down)
        XCTAssertEqual(ArrowKeyNavigationView.arrowDirection(for: try event(126), firstResponder: nil), .up)
        XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(125), firstResponder: NSTextView()))
        XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(126), firstResponder: NSTextField()))
        XCTAssertNil(ArrowKeyNavigationView.arrowDirection(for: try event(123), firstResponder: NSTextField()))
        XCTAssertNil(ArrowKeyNavigationView.arrowDirection(for: try event(124), firstResponder: NSTextView()))
        for flag: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(125, flags: flag), firstResponder: nil))
            XCTAssertNil(ArrowKeyNavigationView.arrowDirection(for: try event(123, flags: flag), firstResponder: nil))
        }
        XCTAssertNil(ArrowKeyNavigationView.direction(for: try event(53), firstResponder: nil))
        XCTAssertNil(ArrowKeyNavigationView.arrowDirection(for: try event(53), firstResponder: nil))
    }

    func testToastPublishesShowReplacementAndDismissal() {
        let manager = ToastManager()
        var messages: [String?] = []
        let subscription = manager.$currentToast.sink { messages.append($0?.message) }
        manager.show("Saved")
        manager.show("Deleted")
        manager.dismiss()
        XCTAssertEqual(messages, [nil, "Saved", "Deleted", nil])
        withExtendedLifetime(subscription) {}
    }

}
