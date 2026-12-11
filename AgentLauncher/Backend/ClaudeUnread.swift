import Foundation

/// Chromium Local Storage has one record for Claude's unread list. Read its committed
/// versions in SSTables and the write-ahead log without opening or locking the live DB.
/// Formats: github.com/google/leveldb/tree/main/doc (table_format.md, log_format.md).
struct ClaudeUnread {
    private let key = Array("_https://claude.ai\0\u{1}epitaxy-unread-v1".utf8)
    private var ids: Set<String> = []
    private var signature: [String: Stamp] = [:]
    private struct Stamp: Equatable {
        let modified: Date?
        let size: Int?
    }

    mutating func read(in root: URL) -> Set<String> {
        do {
            let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
            var stamps: [String: Stamp] = [:]
            for file in files where file.pathExtension == "log" || file.pathExtension == "ldb" || file.lastPathComponent.hasPrefix("MANIFEST-") || file.lastPathComponent == "CURRENT" {
                let attr = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                stamps[file.lastPathComponent] = Stamp(modified: attr.contentModificationDate, size: attr.fileSize)
            }
            guard stamps != signature else { return ids }
            let name = try String(contentsOf: root.appending(path: "CURRENT"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.hasPrefix("MANIFEST-"), UInt64(name.dropFirst(9)) != nil else { throw Invalid.format }
            var manifest = Manifest()
            try logRecords(root.appending(path: name)) { try manifest.apply($0) }
            var latest = Version()
            for number in manifest.tables {
                let table = root.appending(path: String(format: "%06llu.ldb", number))
                try readTable(table, key: key, latest: &latest)
            }
            for log in files where log.pathExtension == "log" {
                guard let number = UInt64(log.deletingPathExtension().lastPathComponent),
                      number >= manifest.log || number == manifest.previous else { continue }
                try logRecords(log) { try latest.applyBatch($0, key: key) }
            }
            if let value = latest.value {
                let encoding: String.Encoding = value.first == 1 ? .isoLatin1 : .utf16LittleEndian
                guard let string = String(data: Data(value.dropFirst()), encoding: encoding) else { throw Invalid.format }
                let saved = try JSONDecoder().decode(Saved.self, from: Data(string.utf8)).state
                ids = Set((saved.unreadIds ?? []) + (saved.explicitUnreadIds ?? []) + [saved.endedUnseenId].compactMap { $0 })
            } else {
                ids = []
            }
            signature = stamps
        } catch {
            // Compaction can replace a table or log during the scan. Retry next poll.
        }
        return ids
    }

    private struct Saved: Decodable {
        let state: State
        struct State: Decodable {
            let unreadIds, explicitUnreadIds: [String]?
            let endedUnseenId: String?
        }
    }
}

private enum Invalid: Error { case format }
private typealias Bytes = ArraySlice<UInt8>

private struct Cursor {
    var bytes: Bytes
    mutating func take(_ count: Int) throws -> Bytes {
        guard count >= 0, count <= bytes.count else { throw Invalid.format }
        let part = bytes.prefix(count)
        bytes = bytes.dropFirst(count)
        return part
    }
    mutating func byte() throws -> UInt8 {
        guard let b = bytes.popFirst() else { throw Invalid.format }
        return b
    }
    mutating func number() throws -> Int {
        var n = 0
        for shift in stride(from: 0, through: 56, by: 7) {
            let b = try byte()
            n |= Int(b & 127) << shift
            if b < 128 { return n }
        }
        throw Invalid.format
    }
    mutating func blob() throws -> Bytes { let n = try number(); return try take(n) }
}

private func little(_ bytes: Bytes) -> UInt64 {
    bytes.reversed().reduce(0) { ($0 << 8) | UInt64($1) }
}

private func logRecords(_ url: URL, handle: (Bytes) throws -> Void) throws {
    let file = [UInt8](try Data(contentsOf: url))
    var fragments = [UInt8]()
    var assembling = false
    for start in stride(from: 0, to: file.count, by: 32768) {
        let end = min(start + 32768, file.count)
        var p = start
        while end - p >= 7 {
            let n = Int(file[p + 4]) | Int(file[p + 5]) << 8
            let type = file[p + 6]
            if type == 0 { break }
            p += 7
            guard n <= end - p else {
                if end == file.count { return } // The writer is still appending this record.
                throw Invalid.format
            }
            let payload = file[p ..< p + n]
            switch type {
            case 1: try handle(payload); assembling = false
            case 2: fragments = Array(payload); assembling = true
            case 3 where assembling: fragments.append(contentsOf: payload)
            case 4 where assembling:
                fragments.append(contentsOf: payload)
                try handle(fragments[...])
                fragments.removeAll(keepingCapacity: true)
                assembling = false
            default: throw Invalid.format
            }
            p += n
        }
    }
}

private struct Manifest {
    var tables = Set<UInt64>()
    var log: UInt64 = 0
    var previous: UInt64 = 0
    mutating func apply(_ bytes: Bytes) throws {
        var c = Cursor(bytes: bytes)
        while !c.bytes.isEmpty {
            switch try c.number() {
            case 1: _ = try c.blob() // comparator
            case 2: log = UInt64(try c.number())
            case 3, 4: _ = try c.number()
            case 5: _ = try c.number(); _ = try c.blob()
            case 6: _ = try c.number(); tables.remove(UInt64(try c.number()))
            case 7:
                _ = try c.number() // level
                tables.insert(UInt64(try c.number()))
                _ = try c.number(); _ = try c.blob(); _ = try c.blob()
            case 9: previous = UInt64(try c.number())
            default: throw Invalid.format
            }
        }
    }
}

private struct Version {
    var sequence: UInt64 = 0
    var value: Bytes?
    mutating func accept(_ seq: UInt64, value: Bytes?) {
        if seq >= sequence { sequence = seq; self.value = value.map { Array($0)[...] } }
    }
    mutating func applyBatch(_ bytes: Bytes, key: [UInt8]) throws {
        var c = Cursor(bytes: bytes)
        let start = little(try c.take(8))
        let count = little(try c.take(4))
        for i in 0 ..< count {
            let type = try c.byte()
            guard type <= 1 else { throw Invalid.format }
            let name = try c.blob(), value = type == 1 ? try c.blob() : nil
            if name.elementsEqual(key) { accept(start &+ i, value: value) }
        }
    }
}

private func entries(_ bytes: Bytes, visit: ([UInt8], Bytes) throws -> Void) throws {
    guard bytes.count >= 4 else { throw Invalid.format }
    let restarts = Int(little(bytes.suffix(4)))
    guard restarts <= (bytes.count - 4) / 4 else { throw Invalid.format }
    var c = Cursor(bytes: bytes.dropLast(4 * (restarts + 1)))
    var key = [UInt8]()
    while !c.bytes.isEmpty {
        let prefix = try c.number(), suffix = try c.number(), size = try c.number()
        guard prefix <= key.count else { throw Invalid.format }
        key.removeLast(key.count - prefix)
        key.append(contentsOf: try c.take(suffix))
        try visit(key, c.take(size))
    }
}

private func readTable(_ url: URL, key: [UInt8], latest: inout Version) throws {
    let file = [UInt8](try Data(contentsOf: url))
    guard file.count >= 48, little(file.suffix(8)) == 0xdb4775248b80fb57 else { throw Invalid.format }
    func block(_ handle: inout Cursor) throws -> Bytes {
        let offset = try handle.number(), size = try handle.number()
        guard offset < file.count, size < file.count - offset else { throw Invalid.format }
        let data = file[offset ..< offset + size]
        switch file[offset + size] {
        case 0: return data
        case 1: return try inflateSnappy(data)[...]
        default: throw Invalid.format
        }
    }
    var footer = Cursor(bytes: file.suffix(48))
    _ = try footer.number(); _ = try footer.number() // metaindex handle
    var passedKey = false
    try entries(block(&footer)) { separator, handle in
        guard !passedKey, separator.count >= 8 else { return }
        let upper = separator.dropLast(8)
        guard !upper.lexicographicallyPrecedes(key) else { return }
        passedKey = !upper.elementsEqual(key)
        var cursor = Cursor(bytes: handle)
        try entries(block(&cursor)) { name, value in
            guard name.count == key.count + 8, name.dropLast(8).elementsEqual(key) else { return }
            let tag = little(name.suffix(8))
            latest.accept(tag >> 8, value: tag & 255 == 1 ? value : nil)
        }
    }
}

// Raw Snappy blocks contain literal runs and back-references (which may overlap).
private func inflateSnappy(_ bytes: Bytes) throws -> [UInt8] {
    var c = Cursor(bytes: bytes)
    let expected = try c.number()
    guard expected <= 64 * 1024 * 1024 else { throw Invalid.format }
    var result = [UInt8]()
    result.reserveCapacity(expected)
    while !c.bytes.isEmpty {
        let tag = Int(try c.byte()), kind = tag & 3
        var length = tag >> 2
        if kind == 0 {
            if length >= 60 { length = Int(little(try c.take(length - 59))) }
            length += 1
            guard length <= expected - result.count else { throw Invalid.format }
            result.append(contentsOf: try c.take(length))
        } else {
            let offset: Int
            if kind == 1 {
                length = 4 + ((tag >> 2) & 7)
                offset = ((tag & 224) << 3) | Int(try c.byte())
            } else {
                length += 1
                offset = Int(little(try c.take(kind == 2 ? 2 : 4)))
            }
            guard offset > 0, offset <= result.count, length <= expected - result.count else { throw Invalid.format }
            for _ in 0 ..< length { result.append(result[result.count - offset]) }
        }
    }
    guard result.count == expected else { throw Invalid.format }
    return result
}
