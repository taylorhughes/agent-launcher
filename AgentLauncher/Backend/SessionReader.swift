import Foundation

struct LocalRecord {
    var session: AgentSession
    var folder: URL?
}

actor SessionReader {
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private var claude = ClaudeSessions()
    private var codexRecords: [LocalRecord] = []
    private var claudeRecords: [LocalRecord] = []

    func snapshot() -> ([AgentSession], [ProjectFolder]) {
        let env = ProcessInfo.processInfo.environment
        let codexRoot = env["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: ".codex")
        let registry = env["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: ".claude")
        do {
            codexRecords = try CodexSessions.read(from: codexRoot)
        } catch { NSLog("Codex session refresh: %@", error.localizedDescription) }
        do {
            claudeRecords = try claude.read(from: home.appending(path: "Library/Application Support/Claude/claude-code-sessions"),
                                            registry: registry.appending(path: "sessions"))
        } catch { NSLog("Claude session refresh: %@", error.localizedDescription) }

        let records = (codexRecords + claudeRecords).sorted {
            if $0.session.lastActivity == $1.session.lastActivity { return $0.session.id < $1.session.id }
            return $0.session.lastActivity > $1.session.lastActivity
        }
        var paths = Set<String>()
        var folders: [ProjectFolder] = []
        for record in records {
            guard let folder = record.folder, paths.insert(folder.path).inserted else { continue }
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: folder.path, isDirectory: &directory), directory.boolValue {
                folders.append(ProjectFolder(url: folder))
                if folders.count == 5 { break }
            }
        }
        return (records.map(\.session), folders)
    }
}

func projectFolder(_ path: String?) -> URL? {
    guard let path, path.hasPrefix("/"),
          !path.contains("/Claude/scratch-workspaces/"),
          !path.contains("/Application Support/AgentLauncher/Scratch/"),
          path.range(of: #"/Documents/Codex/\d{4}-\d\d-\d\d/"#, options: .regularExpression) == nil
    else { return nil }
    let folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    // Linked worktrees point to a shared Git directory. Offer the main checkout in the menu.
    let marker = folder.appending(path: ".git")
    guard (try? marker.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
          let pointer = try? String(contentsOf: marker, encoding: .utf8), pointer.hasPrefix("gitdir: ") else { return folder }
    let gitDir = URL(fileURLWithPath: String(pointer.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines),
                     isDirectory: true, relativeTo: folder)
    guard let common = try? String(contentsOf: gitDir.appending(path: "commondir"), encoding: .utf8) else { return folder }
    let shared = URL(fileURLWithPath: common.trimmingCharacters(in: .whitespacesAndNewlines),
                     isDirectory: true, relativeTo: gitDir).standardizedFileURL
    return shared.lastPathComponent == ".git" ? shared.deletingLastPathComponent() : folder
}
