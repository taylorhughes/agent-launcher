import AppKit
import Combine
import SwiftUI

/// A borderless window that floats over every app and Space and never takes focus
/// from the app the person is working in.
final class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Lets a click act on the panel at once, though its app is never the active one, and
/// reports the pointer coming, going and moving whichever app is active.
private final class PanelHostingView<Content: View>: NSHostingView<Content> {
    var onPointerInside: ((Bool) -> Void)?
    var onActivity: (() -> Void)?
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        tracking = area
        if let window {
            onPointerInside?(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onPointerInside?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointerInside?(false)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onActivity?()
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        onActivity?()
    }
}

/// Keeps the panel in the top left corner of the main screen, and only as tall as what
/// it shows, so the rest of the screen stays clickable. The window grows to the full
/// height before the panel expands or a menu opens, and shrinks back once the
/// animation has finished; the animation itself is SwiftUI's, inside the window.
@MainActor
final class PanelController {
    private let model: LauncherModel
    private let panel = FloatingPanel()
    private var observers: Set<AnyCancellable> = []
    private var shrink: DispatchWorkItem?

    /// A little longer than the panel's own animation.
    private let shrinkDelay: TimeInterval = 0.5

    init(model: LauncherModel) {
        self.model = model
        let host = PanelHostingView(rootView: LauncherView(model: model))
        host.sizingOptions = [] // the window's size is ours, not the content's
        host.onPointerInside = { [weak model] inside in
            if model?.pointerInside != inside { model?.pointerInside = inside }
        }
        host.onActivity = { [weak model] in model?.noteInteraction() }
        panel.contentView = host
        model.prepareForFullHeight = { [weak self] in self?.layout(growing: true) }

        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.layout(immediately: true) }
            .store(in: &observers)
    }

    func show() {
        layout(immediately: true)
        panel.orderFrontRegardless()
    }

    private func layout(immediately: Bool = false, growing: Bool = false) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        model.resizePanel(to: model.panelWidth, availableWidth: visible.width - 2 * Metrics.inset)
        let fullHeight = visible.height
        let expandedHeight = fullHeight - Metrics.inset * 2
        if model.expandedHeight != expandedHeight { model.expandedHeight = expandedHeight }

        let needsFullHeight = growing || model.isExpanded || model.menuAgent != nil
        let height = needsFullHeight ? fullHeight : min(fullHeight, model.collapsedPanelHeight + Metrics.inset * 3)
        let frame = NSRect(x: visible.minX, y: visible.maxY - height,
                           width: model.panelWidth + Metrics.inset * 2, height: height)

        shrink?.cancel()
        if immediately || frame.height >= panel.frame.height {
            panel.setFrame(frame, display: true)
        } else {
            let work = DispatchWorkItem { [weak self] in self?.layout(immediately: true) }
            shrink = work
            DispatchQueue.main.asyncAfter(deadline: .now() + shrinkDelay, execute: work)
        }
    }
}
