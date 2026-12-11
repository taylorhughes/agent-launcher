import Darwin
import Foundation

struct ClaudeSessions {
    private struct Metadata: Decodable {
        let sessionId: String
        let title, cwd, originCwd: String?
        let lastActivityAt, createdAt: Double?
        let isArchived: Bool?
        let pendingToolPermissions: [Permission]?
        struct Permission: Decodable {}
    }

    private struct Runtime: Decodable {
        let pid: Int32
        let hostSessionId: String
        let status: String?
        let statusUpdatedAt, startedAt: Double?

        var isLive: Bool {
            guard pid > 0, let startedAt else { return false }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
            // The registration was created after launch. A younger process has reused the PID.
            return Double(info.pbi_start_tvsec) <= startedAt / 1000
        }
    }

    private struct Cached {
        let modified: Date?
        let size: Int?
        let record: LocalRecord?
    }
    private var cache: [URL: Cached] = [:]
    private let files = FileManager.default
    private let decoder = JSONDecoder()
    private var unread = ClaudeUnread()

    private func runtimes(in registry: URL) -> [String: Runtime] {
        var result: [String: Runtime] = [:]
        for url in (try? files.contentsOfDirectory(at: registry, includingPropertiesForKeys: nil)) ?? [] {
            guard url.pathExtension == "json", let data = try? Data(contentsOf: url),
                  let runtime = try? decoder.decode(Runtime.self, from: data), runtime.isLive,
                  runtime.pid == Int32(url.deletingPathExtension().lastPathComponent) else { continue }
            if (runtime.statusUpdatedAt ?? 0) >= (result[runtime.hostSessionId]?.statusUpdatedAt ?? 0) {
                result[runtime.hostSessionId] = runtime
            }
        }
        return result
    }

    private mutating func record(at url: URL) throws -> LocalRecord? {
        let attrs = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        if let cached = cache[url], cached.modified == attrs.contentModificationDate, cached.size == attrs.fileSize {
            return cached.record
        }
        let metadata = try decoder.decode(Metadata.self, from: Data(contentsOf: url))
        var record: LocalRecord?
        if metadata.isArchived != true, url.deletingPathExtension().lastPathComponent == metadata.sessionId {
            let folder = projectFolder(metadata.originCwd ?? metadata.cwd)
            let session = AgentSession(id: "claude:" + metadata.sessionId, title: metadata.title ?? "Untitled session",
                                       folderName: folder?.lastPathComponent, agent: .claudeCode,
                                       status: metadata.pendingToolPermissions?.isEmpty == false ? .waiting : .idle,
                                       lastActivity: Date(timeIntervalSince1970: (metadata.lastActivityAt ?? metadata.createdAt ?? 0) / 1000))
            record = LocalRecord(session: session, folder: folder)
        }
        cache[url] = Cached(modified: attrs.contentModificationDate, size: attrs.fileSize, record: record)
        return record
    }

    mutating func read(from root: URL, registry: URL) throws -> [LocalRecord] {
        let live = runtimes(in: registry)
        let unreadIDs = unread.read(in: root.deletingLastPathComponent().appending(path: "Local Storage/leveldb"))
        var seen = Set<URL>()
        var records: [String: LocalRecord] = [:]
        func directories(_ parent: URL) throws -> [URL] {
            try files.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        }
        for account in try directories(root) {
            for workspace in try directories(account) {
                let entries = try files.contentsOfDirectory(at: workspace, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
                let names = Set(entries.map(\.lastPathComponent))
                for url in entries where url.pathExtension == "json" && url.lastPathComponent.hasPrefix("local_") {
                    let id = url.deletingPathExtension().lastPathComponent
                    guard !names.contains("deleted_" + id.dropFirst(6)) else { continue }
                    seen.insert(url)
                    let base: LocalRecord?
                    do { base = try record(at: url) }
                    catch { base = cache[url]?.record } // Retry a partial write on the next refresh.
                    guard var row = base else { continue }
                    row.session.isUnread = unreadIDs.contains(id)
                    if let runtime = live[id] {
                        if let stamp = runtime.statusUpdatedAt {
                            row.session.lastActivity = max(row.session.lastActivity, Date(timeIntervalSince1970: stamp / 1000))
                        }
                        switch runtime.status {
                        case "waiting", "waiting_for_input", "needs_input": row.session.status = .waiting
                        case "busy" where row.session.status != .waiting: row.session.status = .working
                        default: break
                        }
                    }
                    if records[id].map({ $0.session.lastActivity >= row.session.lastActivity }) != true {
                        records[id] = row
                    }
                }
            }
        }
        cache = cache.filter { seen.contains($0.key) }
        return Array(records.values)
    }
}
