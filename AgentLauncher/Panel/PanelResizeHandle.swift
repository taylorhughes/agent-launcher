import AppKit
import SwiftUI

/// Only the panel's trailing edge handles drags. Use screen coordinates because
/// the window's bounds change underneath the pointer while dragging.
struct PanelResizeHandle: NSViewRepresentable {
    let model: LauncherModel

    func makeNSView(context: Context) -> Edge {
        let edge = Edge()
        edge.model = model
        edge.toolTip = "Drag to resize"
        return edge
    }

    func updateNSView(_ edge: Edge, context: Context) {
        edge.model = model
    }

    final class Edge: NSView {
        weak var model: LauncherModel?
        private var initialX: CGFloat?
        private var initialWidth: CGFloat = 0

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window, let model else { return }
            initialX = window.convertPoint(toScreen: event.locationInWindow).x
            initialWidth = model.panelWidth
        }

        override func mouseDragged(with event: NSEvent) {
            guard let initialX, let window, let screen = window.screen else { return }
            let x = window.convertPoint(toScreen: event.locationInWindow).x
            model?.resizePanel(to: initialWidth + (x - initialX),
                               availableWidth: screen.visibleFrame.width - 2 * Metrics.inset)
        }

        override func mouseUp(with event: NSEvent) {
            guard initialX != nil else { return }
            mouseDragged(with: event)
            model?.savePanelWidth()
            initialX = nil
        }
    }
}
