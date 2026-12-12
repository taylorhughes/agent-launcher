import SwiftUI

/// Sizes shared by the views and the window.
enum Metrics {
    static let defaultPanelWidth: CGFloat = 280
    static let minimumPanelWidth: CGFloat = 180
    static let rowHeight: CGFloat = 44
    static let footerHeight: CGFloat = 41
    static let listTopPadding: CGFloat = 4
    /// Space between the panel and the screen edge, and room for its shadow.
    static let inset: CGFloat = 12
}

enum PanelPresentation { case compact, expanded, folderMenu }

/// Everything the panel draws. A backend fills `sessions` and `recentFolders`;
/// the views read them and call the action methods at the bottom.
@MainActor
final class LauncherModel: ObservableObject {
    // MARK: Data, set by the backend

    /// Every known session, in any order.
    @Published var sessions: [AgentSession] = [] {
        didSet {
            updateUnreadRows(previous: oldValue)
            // The pointer may already be here when the first backend snapshot arrives.
            if pointerInside && heldRows == nil { captureRowOrder() }
        }
    }
    /// Folders offered by the + buttons, most recent first.
    @Published var recentFolders: [ProjectFolder] = []

    // MARK: UI state

    @Published private(set) var isExpanded = false {
        didSet {
            collapseAfterVisit = false
            if pointerInside && isExpanded != oldValue { captureRowOrder() }
            restartAutoCollapse()
        }
    }
    /// The agent whose new-session menu is open.
    @Published private(set) var menuAgent: Agent? { didSet { restartAutoCollapse() } }
    /// Whether the pointer is over the panel's window. The window sets it.
    var pointerInside = false {
        didSet {
            guard pointerInside != oldValue else { return }
            if pointerInside {
                captureRowOrder()
            } else {
                heldRows = nil
                if collapseAfterVisit { isExpanded = false }
            }
            restartAutoCollapse()
        }
    }

    // Hold the rows themselves so even a session removed by a refresh keeps its slot.
    @Published private var heldRows: [AgentSession]?
    private var collapseAfterVisit = false
    /// Refreshes the relative times displayed beside the rows.
    @Published private(set) var now = Date()
    /// The panel's height when expanded; the window sets it from the screen.
    @Published var expandedHeight: CGFloat = 700

    @Published private(set) var panelWidth: CGFloat

    func resizePanel(to width: CGFloat, availableWidth: CGFloat) {
        let fitted = min(max(width.rounded(), Metrics.minimumPanelWidth), availableWidth)
        if fitted != panelWidth { panelWidth = fitted }
    }

    func savePanelWidth() {
        preferences.set(Double(panelWidth), forKey: "panelWidth")
    }

    var backend: LauncherBackend?

    /// Called before the panel expands or a menu opens, so the window can grow first.
    /// The state changes on the next turn of the run loop: a window that resized in the
    /// same update as the panel was animated along with it, and the panel left its corner.
    var prepareForGrowth: ((PanelPresentation) -> Void)?

    /// An expanded panel or open menu closes itself this long after the pointer leaves.
    var autoCollapseDelay: TimeInterval = 25
    private var autoCollapse: DispatchWorkItem?

    /// Admit recent unread sessions on discovery, then keep them until read.
    static let unreadWindow: TimeInterval = 24 * 60 * 60
    static let collapsedRowTarget = 4

    private var clock: Timer?

    private let preferences: UserDefaults
    @Published private var lastOpened: [String: Date]
    private var retainedUnread: Set<String>
    @Published private var pendingReads: [String: Task<Void, Never>] = [:]

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let savedWidth = preferences.double(forKey: "panelWidth")
        panelWidth = savedWidth.isFinite && savedWidth >= Metrics.minimumPanelWidth ? savedWidth : Metrics.defaultPanelWidth
        lastOpened = preferences.dictionary(forKey: "lastOpenedBySession") as? [String: Date] ?? [:]
        retainedUnread = Set(preferences.stringArray(forKey: "retainedUnreadSessions") ?? [])
        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
    }

    // MARK: Derived lists

    var sortedSessions: [AgentSession] {
        // Only the display copy includes launcher visits. Agent snapshots retain their
        // original timestamps for detecting new activity and admitting unread rows.
        sessions.map { session in
            var row = session
            if pendingReads[row.id] != nil { row.isUnread = false }
            if let opened = lastOpened[row.id] { row.lastActivity = max(row.lastActivity, opened) }
            return row
        }.sorted {
            if $0.lastActivity == $1.lastActivity { return $0.id < $1.id }
            return $0.lastActivity > $1.lastActivity
        }
    }

    var activeSessions: [AgentSession] {
        sortedSessions.enumerated().compactMap { index, session in
            if index < Self.collapsedRowTarget || session.status == .working ||
                (session.isUnread && retainedUnread.contains(session.id)) {
                return session
            }
            return nil
        }
    }

    private func captureRowOrder() {
        let rows = isExpanded ? sortedSessions : activeSessions
        heldRows = rows.isEmpty ? nil : rows
    }

    var displayedSessions: [AgentSession] {
        guard let heldRows else { return isExpanded ? sortedSessions : activeSessions }
        let latest = Dictionary(uniqueKeysWithValues: sortedSessions.map { ($0.id, $0) })
        return heldRows.map { latest[$0.id] ?? $0 }
    }

    private func updateUnreadRows(previous: [AgentSession]) {
        let recentlyUsed = Set(sortedSessions.prefix(Self.collapsedRowTarget).map(\.id))
        let previouslyRead = Set(previous.lazy.filter { !$0.isUnread }.map(\.id))
        let cutoff = Date().addingTimeInterval(-Self.unreadWindow)
        var next = retainedUnread
        for session in sessions {
            if !session.isUnread {
                next.remove(session.id)
                if let timer = pendingReads[session.id] {
                    timer.cancel()
                    pendingReads.removeValue(forKey: session.id)
                }
            } else if session.lastActivity >= cutoff || session.status == .working ||
                        recentlyUsed.contains(session.id) || previouslyRead.contains(session.id) {
                next.insert(session.id)
            }
        }
        // A temporarily missing index is not a read receipt. Only observed read rows clear a flag.
        if next != retainedUnread {
            retainedUnread = next
            preferences.set(next.sorted(), forKey: "retainedUnreadSessions")
        }
    }

    var collapsedPanelHeight: CGFloat {
        let count = isExpanded ? activeSessions.count : (heldRows?.count ?? activeSessions.count)
        let rows = max(count, 1) // the empty row
        return CGFloat(rows) * Metrics.rowHeight + Metrics.listTopPadding + Metrics.footerHeight
    }

    var panelHeight: CGFloat { isExpanded ? expandedHeight : collapsedPanelHeight }

    // MARK: Actions

    func toggleExpanded() {
        menuAgent = nil
        if isExpanded {
            isExpanded = false
        } else {
            afterGrowing(to: .expanded) { $0.isExpanded = true }
        }
    }

    private func afterGrowing(to presentation: PanelPresentation, _ change: @escaping (LauncherModel) -> Void) {
        prepareForGrowth?(presentation)
        DispatchQueue.main.async { [weak self] in
            if let self { change(self) }
        }
    }

    /// The pointer moved or scrolled in the panel: the person is still using it.
    func noteInteraction() { restartAutoCollapse() }

    private func restartAutoCollapse() {
        autoCollapse?.cancel()
        autoCollapse = nil
        guard isExpanded || menuAgent != nil, !pointerInside else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.menuAgent = nil
            self?.isExpanded = false
        }
        autoCollapse = work
        DispatchQueue.main.asyncAfter(deadline: .now() + autoCollapseDelay, execute: work)
    }

    func open(_ session: AgentSession) {
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        lastOpened[session.id] = Date()
        preferences.set(lastOpened, forKey: "lastOpenedBySession")
        menuAgent = nil
        if isExpanded && pointerInside {
            collapseAfterVisit = true
        } else {
            isExpanded = false
        }
        guard backend?.open(session) == true,
              sessions.contains(where: { $0.id == session.id && $0.isUnread }) else { return }
        let id = session.id
        pendingReads[id]?.cancel()
        pendingReads[id] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            self?.pendingReads.removeValue(forKey: id)
        }
    }

    func toggleMenu(for agent: Agent) {
        if menuAgent == agent {
            menuAgent = nil
        } else if menuAgent != nil || isExpanded {
            menuAgent = agent
        } else {
            afterGrowing(to: .folderMenu) { $0.menuAgent = agent }
        }
    }

    /// `folder` nil means "No project".
    func startSession(agent: Agent, in folder: ProjectFolder?) {
        menuAgent = nil
        backend?.startSession(agent: agent, in: folder)
    }

    func closeMenu() { menuAgent = nil }
}

extension AgentSession {
    /// "now", "6m", "2h", "3d".
    func ago(from now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(lastActivity))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86400: return "\(Int(seconds / 3600))h"
        default: return "\(Int(seconds / 86400))d"
        }
    }
}
