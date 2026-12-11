import Foundation

/// Made-up sessions so the panel can be drawn and tried before the real backend exists.
/// `AL_SAMPLE=empty` in the environment gives the nothing-active state.
@MainActor
final class SampleBackend: LauncherBackend {
    func start(updating model: LauncherModel) {
        let empty = ProcessInfo.processInfo.environment["AL_SAMPLE"] == "empty"
        let now = Date()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

        let rows: [(String, String?, Agent, SessionStatus, Double)] = [
            ("Add a reading list", "library", .claudeCode, .working, 0),
            ("Sort recipes by name", "cookbook", .claudeCode, .working, 0),
            ("Choose a calendar layout", "calendar", .claudeCode, .waiting, 6),
            ("Sketch a new idea", nil, .codex, .idle, 12),
            ("Group books by author", "library", .claudeCode, .idle, 125),
            ("Test date formatting", "calendar", .codex, .idle, 160),
            ("Add a recipe filter", "cookbook", .codex, .idle, 185),
            ("Check the empty state", "notebook", .claudeCode, .idle, 200),
            ("Support dark mode", "calendar", .codex, .idle, 270),
            ("Review bookmark sorting", "library", .codex, .idle, 300),
            ("Update the help text", "notebook", .codex, .idle, 305),
            ("Try a different layout", nil, .claudeCode, .idle, 430),
            ("Add keyboard shortcuts", "sketchpad", .claudeCode, .idle, 1_500),
            ("Test the search field", "library", .claudeCode, .idle, 1_700),
            ("Resize the preview", "sketchpad", .codex, .idle, 3_000),
            ("Improve print spacing", "cookbook", .claudeCode, .idle, 3_200),
        ]
        model.sessions = rows.prefix(empty ? 0 : rows.count).enumerated().map { index, row in
            AgentSession(id: "sample:\(index)", title: row.0, folderName: row.1, agent: row.2,
                         status: row.3, lastActivity: ago(row.4))
        }

        let documents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        model.recentFolders = ["library", "cookbook", "calendar", "notebook", "sketchpad"].map {
            ProjectFolder(url: documents.appendingPathComponent($0))
        }
    }

    func open(_ session: AgentSession) -> Bool {
        NSLog("open %@", session.id)
        return true
    }

    func startSession(agent: Agent, in folder: ProjectFolder?) {
        NSLog("start %@ in %@", agent.rawValue, folder?.url.path ?? "(no project)")
    }
}
