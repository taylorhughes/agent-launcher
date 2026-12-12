import AppKit
import Combine
import SwiftUI

/// A borderless window that floats over every app and Space and never takes focus
/// from the app the person is working in.
final class FloatingPanel: NSPanel {
    /// The proposed window top left and pointer location, both in screen coordinates.
    var moveFromRow: ((NSPoint, NSPoint) -> Void)?

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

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

/// Keeps the panel at its chosen position on screen, and only as tall as what
/// it shows, so the rest of the screen stays clickable. The window grows to the required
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

    private let preferences: UserDefaults
    private var displayID: Int?
    /// Distance from the top left of the display's usable area.
    private var offset: NSPoint

    init(model: LauncherModel, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let position = preferences.dictionary(forKey: "panelPosition")
        displayID = position?["display"] as? Int
        offset = NSPoint(x: position?["left"] as? CGFloat ?? 0, y: position?["top"] as? CGFloat ?? 0)
        self.model = model
        panel.moveFromRow = { [weak self] topLeft, pointer in
            self?.move(to: topLeft, pointer: pointer)
        }
        let host = PanelHostingView(rootView: LauncherView(model: model))
        host.sizingOptions = [] // the window's size is ours, not the content's
        host.onPointerInside = { [weak model] inside in
            if model?.pointerInside != inside { model?.pointerInside = inside }
        }
        host.onActivity = { [weak model] in model?.noteInteraction() }
        panel.contentView = host
        model.prepareForGrowth = { [weak self] in self?.layout(preparing: $0) }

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

    private func move(to topLeft: NSPoint, pointer: NSPoint) {
        let underPointer = NSScreen.screens.first { $0.frame.contains(pointer) }
        guard let screen = underPointer ?? panel.screen ?? NSScreen.main else { return }
        displayID = screen.displayID
        offset = NSPoint(x: topLeft.x - screen.visibleFrame.minX, y: screen.visibleFrame.maxY - topLeft.y)
        layout(immediately: true)
        if let displayID {
            preferences.set(["display": displayID, "left": offset.x, "top": offset.y], forKey: "panelPosition")
        }
    }

    private func layout(immediately: Bool = false, preparing: PanelPresentation? = nil) {
        let chosen = NSScreen.screens.first { $0.displayID == displayID }
        guard let screen = chosen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        model.resizePanel(to: model.panelWidth, availableWidth: visible.width - 2 * Metrics.inset)
        let fullHeight = visible.height
        // Fit the expanded list below its anchor when possible. Dragging the anchor itself is unrestricted.
        let minimumHeight = Metrics.rowHeight + Metrics.footerHeight + Metrics.inset * 2
        let expandedWindowHeight = min(fullHeight, max(minimumHeight, fullHeight - offset.y))
        let expandedHeight = expandedWindowHeight - Metrics.inset * 2
        if model.expandedHeight != expandedHeight { model.expandedHeight = expandedHeight }

        let presentation = preparing ?? (model.isExpanded ? .expanded : model.menuAgent == nil ? .compact : .folderMenu)
        let compactHeight = model.collapsedPanelHeight + Metrics.inset * 3
        let height: CGFloat
        switch presentation {
        case .expanded:
            height = expandedWindowHeight
        case .compact:
            height = min(compactHeight, fullHeight)
        case .folderMenu:
            height = min(compactHeight + 6 + NewSessionMenu.height(folderCount: model.recentFolders.count), fullHeight)
        }
        let width = model.panelWidth + Metrics.inset * 2
        let frame = NSRect(x: visible.minX + offset.x, y: visible.maxY - offset.y - height,
                           width: width, height: height)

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

private extension NSScreen {
    var displayID: Int? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? Int }
}
