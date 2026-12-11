import AppKit

@MainActor
final class LocalBackend: LauncherBackend {
    private let reader = SessionReader()
    private let openURL: (URL) -> Bool

    init(openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.openURL = openURL
    }

    private var refresh: Task<Void, Never>?

    func start(updating model: LauncherModel) {
        refresh?.cancel()
        refresh = Task { [weak model, reader] in
            while !Task.isCancelled {
                let (sessions, folders) = await reader.snapshot()
                guard let model, !Task.isCancelled else { return }
                if model.sessions != sessions { model.sessions = sessions }
                if model.recentFolders != folders { model.recentFolders = folders }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func open(_ session: AgentSession) -> Bool {
        let parts = session.id.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return false }
        let id = String(parts[1])
        switch session.agent {
        case .claudeCode:
            return launch(agent: .claudeCode, path: "/continue", items: [URLQueryItem(name: "session", value: id)])
        case .codex:
            return launch(agent: .codex, path: "/" + id, items: [])
        }
    }

    func startSession(agent: Agent, in folder: ProjectFolder?) {
        var items: [URLQueryItem] = []
        if agent == .codex { items.append(URLQueryItem(name: "mode", value: "codex")) }
        if let folder {
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.url.path, isDirectory: &directory),
                  directory.boolValue else {
                showError("Folder unavailable", detail: folder.url.path)
                return
            }
            items.append(URLQueryItem(name: agent == .codex ? "path" : "folder", value: folder.url.path))
        }
        if folder == nil && agent == .claudeCode {
            // Claude's folderless URL restores its last checkout. Give this draft an
            // empty directory so a projectless task cannot accidentally run in that repo.
            do {
                let scratch = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                          appropriateFor: nil, create: true)
                    .appending(path: "AgentLauncher/Scratch/\(UUID().uuidString)/No project", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
                items.append(URLQueryItem(name: "folder", value: scratch.path))
            } catch {
                showError("Couldn’t open a projectless draft", detail: error.localizedDescription)
                return
            }
        }
        launch(agent: agent, path: "/new", items: items)
    }

    @discardableResult
    private func launch(agent: Agent, path: String, items: [URLQueryItem]) -> Bool {
        var components = URLComponents()
        components.scheme = agent == .codex ? "codex" : "claude"
        components.host = agent == .codex ? "threads" : "code"
        components.path = path
        if !items.isEmpty {
            components.queryItems = items
            // URLSearchParams in both desktop apps interprets an unescaped + as a space.
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url, openURL(url) else {
            showError("Couldn’t open \(agent.displayName)", detail: "Check that the desktop app is installed.")
            return false
        }
        return true
    }

    private func showError(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
