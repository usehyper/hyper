import AppKit
import SwiftUI

struct WindowPointerTrackingView: NSViewRepresentable {
    let cursor: NSCursor
    let onBegan: (NSPoint) -> Void
    let onChanged: (NSPoint) -> Void
    let onEnded: (NSPoint) -> Void
    let onClicked: () -> Void

    func makeNSView(context: Context) -> PointerView {
        PointerView(
            cursor: cursor,
            onBegan: onBegan,
            onChanged: onChanged,
            onEnded: onEnded,
            onClicked: onClicked
        )
    }

    func updateNSView(_ view: PointerView, context: Context) {
        view.cursor = cursor
        view.onBegan = onBegan
        view.onChanged = onChanged
        view.onEnded = onEnded
        view.onClicked = onClicked
        view.window?.invalidateCursorRects(for: view)
    }

    final class PointerView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }

        var cursor: NSCursor
        var onBegan: (NSPoint) -> Void
        var onChanged: (NSPoint) -> Void
        var onEnded: (NSPoint) -> Void
        var onClicked: () -> Void

        init(
            cursor: NSCursor,
            onBegan: @escaping (NSPoint) -> Void,
            onChanged: @escaping (NSPoint) -> Void,
            onEnded: @escaping (NSPoint) -> Void,
            onClicked: @escaping () -> Void
        ) {
            self.cursor = cursor
            self.onBegan = onBegan
            self.onChanged = onChanged
            self.onEnded = onEnded
            self.onClicked = onClicked
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: cursor)
        }

        override func mouseDown(with event: NSEvent) {
            cursor.set()
            let start = NSEvent.mouseLocation
            var dragged = false
            onBegan(start)
            let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
            // Once Core detaches, its NSPanel moves underneath the pointer.
            // Reading from that window's queue loses the remaining drag
            // sequence. Capture from the application event-tracking loop so
            // mouse ownership survives window movement and display crossings
            // until the physical button is released.
            while let next = NSApp.nextEvent(
                matching: mask,
                until: .distantFuture,
                inMode: .eventTracking,
                dequeue: true
            ) {
                switch next.type {
                case .leftMouseDragged:
                    let point = NSEvent.mouseLocation
                    dragged = dragged || hypot(point.x - start.x, point.y - start.y) >= 4
                    if dragged { onChanged(point) }
                case .leftMouseUp:
                    cursor.set()
                    onEnded(NSEvent.mouseLocation)
                    if !dragged { onClicked() }
                    return
                default:
                    break
                }
            }
            cursor.set()
            onEnded(NSEvent.mouseLocation)
            if !dragged { onClicked() }
        }
    }
}
