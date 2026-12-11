import Darwin
import Foundation
import SQLite3

enum CodexSessions {
    /// One read-only SQLite snapshot per query, including the desktop app's live WAL.
    private static func query(_ file: URL, _ sql: String, row: (OpaquePointer) -> Void) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        func error() -> NSError {
            NSError(domain: "CodexSessionIndex", code: Int(sqlite3_errcode(db)), userInfo:
                    [NSLocalizedDescriptionKey: "\(file.lastPathComponent): \(String(cString: sqlite3_errmsg(db)))"])
        }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw error() }
        sqlite3_busy_timeout(db, 500)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw error() }
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            row(statement)
            result = sqlite3_step(statement)
        }
        guard result == SQLITE_DONE else { throw error() }
    }

    private static func text(_ row: OpaquePointer, _ index: Int32) -> String {
        sqlite3_column_text(row, index).map { String(cString: $0) } ?? ""
    }

    private static func hasWriter(for id: String, root: URL) -> Bool {
        let fd = Darwin.open(root.appending(path: "thread-writer-locks/\(id).lock").path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        return fcntl(fd, F_GETLK, &lock) == 0 && lock.l_type != F_UNLCK
    }

    static func read(from root: URL) throws -> [LocalRecord] {
        var turns: [String: (status: String, time: Double)] = [:]
        let history = root.appending(path: "thread_history_1.sqlite")
        if FileManager.default.fileExists(atPath: history.path) {
            try query(history, """
                SELECT thread_id, status, coalesce(completed_at, started_at) FROM (
                    SELECT thread_id, status, completed_at, started_at,
                        row_number() OVER (PARTITION BY thread_id ORDER BY rollout_ordinal DESC) AS n
                    FROM thread_turns
                ) WHERE n = 1
                """) { row in turns[text(row, 0)] = (text(row, 1), sqlite3_column_double(row, 2)) }
        }
        var records: [LocalRecord] = []
        try query(root.appending(path: "state_5.sqlite"), """
            SELECT id, coalesce(nullif(name,''), substr(title,1,120)), cwd,
                   coalesce(nullif(updated_at_ms,0),updated_at*1000),
                   EXISTS(SELECT 1 FROM thread_read_receipts r WHERE r.thread_id=threads.id
                          AND r.first_unread_turn IS NOT NULL)
            FROM threads WHERE archived=0 AND attached_thread_parent_id IS NULL
              AND thread_source IN ('user','chatgpt_handoff','voice_chat','avatar_quick_chat')
            """) { row in
            let id = text(row, 0), title = text(row, 1)
            let turn = turns[id]
            let working = turn?.status == "inProgress" && hasWriter(for: id, root: root)
            let folder = projectFolder(text(row, 2))
            let activity = max(sqlite3_column_double(row, 3) / 1000, turn?.time ?? 0)
            let session = AgentSession(id: "codex:" + id, title: title.isEmpty ? "Untitled session" : title,
                                       folderName: folder?.lastPathComponent, agent: .codex,
                                       status: working ? .working : .idle, isUnread: sqlite3_column_int(row, 4) != 0,
                                       lastActivity: Date(timeIntervalSince1970: activity))
            records.append(LocalRecord(session: session, folder: folder))
        }
        return records
    }
}
