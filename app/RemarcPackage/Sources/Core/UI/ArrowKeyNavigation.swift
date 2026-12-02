import AppKit
import SwiftUI

package enum ArrowKeyDirection: Equatable, Sendable {
    case up
    case down
    case left
    case right
}

package extension View {
    @ViewBuilder
    package func remarcArrowKeys(onMove: @escaping (Int) -> Void) -> some View {
        if #available(macOS 14, *) {
            self
                .onKeyPress(.downArrow) {
                    onMove(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    onMove(-1)
                    return .handled
                }
        } else {
            background(LegacyArrowKeyNavigation(onDirection: { direction in
                switch direction {
                case .down: onMove(1)
                case .up: onMove(-1)
                case .left, .right: break
                }
            }, handleHorizontal: false))
        }
    }

    @ViewBuilder
    package func remarcArrowKeys(onDirection: @escaping (ArrowKeyDirection) -> Void) -> some View {
        if #available(macOS 14, *) {
            self
                .onKeyPress(.downArrow) {
                    onDirection(.down)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    onDirection(.up)
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    onDirection(.left)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    onDirection(.right)
                    return .handled
                }
        } else {
            background(LegacyArrowKeyNavigation(onDirection: onDirection, handleHorizontal: true))
        }
    }
}

private struct LegacyArrowKeyNavigation: NSViewRepresentable {
    package var onDirection: (ArrowKeyDirection) -> Void
    package var handleHorizontal: Bool

    package func makeNSView(context: Context) -> ArrowKeyNavigationView {
        ArrowKeyNavigationView(onDirection: onDirection, handleHorizontal: handleHorizontal)
    }

    package func updateNSView(_ view: ArrowKeyNavigationView, context: Context) {
        view.onDirection = onDirection
        view.handleHorizontal = handleHorizontal
    }

    package static func dismantleNSView(_ view: ArrowKeyNavigationView, coordinator: ()) {
        view.stopMonitoring()
    }
}

@MainActor
package final class ArrowKeyNavigationView: NSView {
    package var onDirection: (ArrowKeyDirection) -> Void
    package var handleHorizontal: Bool
    private var monitor: Any?

    package init(onMove: @escaping (Int) -> Void) {
        self.onDirection = { direction in
            switch direction {
            case .down: onMove(1)
            case .up: onMove(-1)
            case .left, .right: break
            }
        }
        self.handleHorizontal = false
        super.init(frame: .zero)
    }

    package init(onDirection: @escaping (ArrowKeyDirection) -> Void, handleHorizontal: Bool = true) {
        self.onDirection = onDirection
        self.handleHorizontal = handleHorizontal
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    package override func hitTest(_ point: NSPoint) -> NSView? { nil }

    package override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window,
                  event.window === window, window.isKeyWindow, window.isVisible,
                  !self.isHiddenOrHasHiddenAncestor,
                  let direction = Self.arrowDirection(for: event, firstResponder: window.firstResponder)
            else { return event }
            if !self.handleHorizontal && (direction == .left || direction == .right) {
                return event
            }
            self.onDirection(direction)
            return nil
        }
    }

    package func stopMonitoring() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    package static func arrowDirection(for event: NSEvent, firstResponder: NSResponder?) -> ArrowKeyDirection? {
        // Search fields and comment editors keep their native caret navigation.
        guard !(firstResponder is NSTextView), !(firstResponder is NSTextField),
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        else { return nil }
        switch event.keyCode {
        case 123: return .left
        case 124: return .right
        case 125: return .down
        case 126: return .up
        default: return nil
        }
    }

    package static func direction(for event: NSEvent, firstResponder: NSResponder?) -> Int? {
        switch arrowDirection(for: event, firstResponder: firstResponder) {
        case .down: return 1
        case .up: return -1
        case .left, .right, nil: return nil
        }
    }
}
