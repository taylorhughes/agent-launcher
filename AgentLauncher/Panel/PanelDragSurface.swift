import AppKit
import SwiftUI

/// Handles pointer input on a row while its SwiftUI button supplies keyboard and accessibility actions.
struct PanelDragSurface: NSViewRepresentable {
    var click: () -> Void = {}

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) { view.click = click }

    final class Surface: NSView {
        var click: (() -> Void)?
        private var pressedAt: NSPoint?
        private var originalTopLeft = NSPoint.zero
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            pressedAt = window.convertPoint(toScreen: event.locationInWindow)
            originalTopLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let pressedAt, let panel = window as? FloatingPanel else { return }
            let point = panel.convertPoint(toScreen: event.locationInWindow)
            let dx = point.x - pressedAt.x
            let dy = point.y - pressedAt.y
            guard dragging || hypot(dx, dy) >= 4 else { return }
            dragging = true
            panel.moveFromRow?(NSPoint(x: originalTopLeft.x + dx, y: originalTopLeft.y + dy), point)
        }

        override func mouseUp(with event: NSEvent) {
            guard pressedAt != nil else { return }
            pressedAt = nil
            if !dragging && bounds.contains(convert(event.locationInWindow, from: nil)) { click?() }
            dragging = false
        }
    }
}
