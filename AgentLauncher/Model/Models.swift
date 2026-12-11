import SwiftUI

/// A coding agent whose sessions the launcher lists.
enum Agent: String, CaseIterable, Identifiable {
    case claudeCode
    case codex

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// The image in Assets.xcassets.
    var iconName: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex"
        }
    }

    /// The colour of the agent's name in a row.
    var tint: Color {
        switch self {
        case .claudeCode: Color(red: 1.0, green: 0.72, blue: 0.58)
        case .codex: Color(red: 0.56, green: 0.89, blue: 0.82)
        }
    }
}

enum SessionStatus {
    /// The agent is running a turn right now.
    case working
    /// The agent stopped and needs the person: a question, a permission, a review.
    case waiting
    /// Nothing is happening.
    case idle
}

struct AgentSession: Identifiable, Equatable {
    /// Unique across agents, e.g. "claude:local_…" or "codex:01a2…".
    let id: String
    var title: String
    /// The repository or folder name; nil shows "No repo".
    var folderName: String?
    var agent: Agent
    var status: SessionStatus
    var isUnread = false
    var lastActivity: Date
}

struct ProjectFolder: Identifiable, Equatable {
    var url: URL

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var displayPath: String { (url.path as NSString).abbreviatingWithTildeInPath }
}
