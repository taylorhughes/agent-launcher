import Foundation

/// The seam between the panel and the agents. The UI never reads session files or
/// opens apps itself: a backend fills the model and carries out what the person clicks.
/// The live and sample backends share the same actions.
@MainActor
protocol LauncherBackend: AnyObject {
    /// Set `model.sessions` and `model.recentFolders` now, and keep them current.
    func start(updating model: LauncherModel)

    /// Return true when the system accepts the link to this session.
    @discardableResult func open(_ session: AgentSession) -> Bool

    /// Start a new session of `agent` in `folder`. A nil folder means the person
    /// picked "No project".
    func startSession(agent: Agent, in folder: ProjectFolder?)
}
